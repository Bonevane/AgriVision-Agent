import 'dart:ffi';
import 'dart:io';

/// Asks the kernel to page out the parts of [path] mapped into this process.
///
/// On the GPU backend LiteRT-LM maps the whole .litertlm and reads it to copy
/// the weights into graphics memory; the mapped pages then stay resident and
/// count against the app (about 2 GB on a Pixel 9 Pro), though the decoder
/// now runs from the GPU's copy. MADV_PAGEOUT drops clean file pages (and
/// swaps out any changed private ones, so nothing is lost); a page the
/// runtime touches again (the embedding rows read on the CPU) is read back
/// from the file. Not for the CPU backend: it reads the decoder pages for
/// every token. Returns the bytes advised; 0 where unsupported.
int releaseMappedFile(String path) {
  if (!Platform.isAndroid && !Platform.isLinux) return 0;
  final name = path.split('/').last;
  final List<String> maps;
  try {
    maps = File('/proc/self/maps').readAsLinesSync();
  } catch (_) {
    return 0;
  }
  final madvise = DynamicLibrary.process()
      .lookupFunction<Int32 Function(Pointer<Void>, IntPtr, Int32), int Function(Pointer<Void>, int, int)>('madvise');
  const madvPageout = 21;
  var bytes = 0;
  for (final l in maps) {
    if (!l.endsWith(name)) continue;
    final range = l.split(' ').first.split('-');
    final start = int.parse(range[0], radix: 16);
    final end = int.parse(range[1], radix: 16);
    if (madvise(Pointer<Void>.fromAddress(start), end - start, madvPageout) == 0) bytes += end - start;
  }
  return bytes;
}
