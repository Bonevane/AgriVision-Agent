import 'dart:async';
import 'dart:io';

/// Snapshot of an in-progress download, with enough detail for a real
/// progress UI (bytes, speed, ETA) rather than just a bare percentage.
class ResumableDownloadProgress {
  final int bytesDownloaded;
  final int totalBytes;
  final double bytesPerSecond;

  const ResumableDownloadProgress({
    required this.bytesDownloaded,
    required this.totalBytes,
    required this.bytesPerSecond,
  });

  double get fraction => totalBytes > 0 ? bytesDownloaded / totalBytes : 0;
  int get percent => (fraction * 100).round();

  Duration? get eta {
    if (bytesPerSecond <= 0 || totalBytes <= 0) return null;
    final remaining = totalBytes - bytesDownloaded;
    return Duration(seconds: (remaining / bytesPerSecond).round());
  }
}

/// Downloads a URL to [destinationPath] with real HTTP Range-based resume.
///
/// Written because flutter_gemma's built-in downloader deliberately disables
/// pause/resume for any huggingface.co URL (`allowPause = !isHuggingFaceUrl`,
/// no public override) — combined with a hard connection timeout, that
/// means a multi-GB HF download restarts from byte zero on every retry,
/// regardless of how fast the connection is. This downloader keeps a `.part`
/// file and resumes from its current length via `Range: bytes=<n>-` on
/// every retry, only falling back to a full restart if the server doesn't
/// honor the Range request (rare, but handled).
class ResumableDownloader {
  Future<String> download({
    required String url,
    required String destinationPath,
    void Function(ResumableDownloadProgress progress)? onProgress,
    int maxAttempts = 8,
  }) async {
    final partFile = File('$destinationPath.part');
    await partFile.parent.create(recursive: true);

    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        await _downloadOnce(url: url, partFile: partFile, onProgress: onProgress);
        final destFile = File(destinationPath);
        if (await destFile.exists()) await destFile.delete();
        await partFile.rename(destFile.path);
        return destinationPath;
      } catch (e) {
        lastError = e;
        if (attempt == maxAttempts) break;
        await Future.delayed(Duration(seconds: (attempt * 3).clamp(1, 30)));
      }
    }
    throw StateError('Download failed after $maxAttempts attempts: $lastError');
  }

  Future<void> _downloadOnce({
    required String url,
    required File partFile,
    void Function(ResumableDownloadProgress)? onProgress,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 30);
    try {
      var existingBytes = await partFile.exists() ? await partFile.length() : 0;

      final request = await client.getUrl(Uri.parse(url));
      if (existingBytes > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
      }
      final response = await request.close();

      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw HttpException('Unexpected HTTP status ${response.statusCode} for $url');
      }

      final resumed = response.statusCode == HttpStatus.partialContent;
      if (existingBytes > 0 && !resumed) {
        // Server ignored our Range request — it's sending the full file
        // from byte 0, so the partial data we had is now misaligned. Start
        // the part file over rather than corrupting it with an append.
        existingBytes = 0;
      }

      final contentLength = response.contentLength;
      final totalBytes = contentLength >= 0
          ? (resumed ? existingBytes + contentLength : contentLength)
          : -1;

      final sink = partFile.openWrite(
        mode: resumed ? FileMode.append : FileMode.write,
      );

      var received = resumed ? existingBytes : 0;
      var windowBytes = 0;
      var windowStart = DateTime.now();

      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        windowBytes += chunk.length;

        final elapsedMs = DateTime.now().difference(windowStart).inMilliseconds;
        if (elapsedMs >= 500) {
          onProgress?.call(ResumableDownloadProgress(
            bytesDownloaded: received,
            totalBytes: totalBytes,
            bytesPerSecond: windowBytes / (elapsedMs / 1000),
          ));
          windowBytes = 0;
          windowStart = DateTime.now();
        }
      }

      await sink.flush();
      await sink.close();

      // Verify the transfer actually completed. A dropped connection can end
      // the response stream cleanly instead of throwing, in which case the
      // loop above simply exits early. Without this check the truncated .part
      // is renamed over the destination and reported as a success, and the
      // caller then installs a partial model -- which surfaces much later and
      // far less helpfully as "All FFI backends failed. Model may be invalid".
      final onDisk = await partFile.length();
      if (totalBytes > 0 && onDisk != totalBytes) {
        throw StateError(
          'Incomplete download: got $onDisk of $totalBytes bytes. '
          'Retrying will resume from the partial file.',
        );
      }

      onProgress?.call(ResumableDownloadProgress(
        bytesDownloaded: received,
        totalBytes: totalBytes > 0 ? totalBytes : received,
        bytesPerSecond: 0,
      ));
    } finally {
      client.close(force: true);
    }
  }
}
