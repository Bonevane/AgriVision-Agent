# ONNX Runtime resolves Java classes and methods from native code via JNI
# (GetMethodID by name). R8 renames those members in release builds, so the
# lookup fails and the JVM aborts the process:
#
#   art::JNI::GetMethodID(...) -> JniAbort
#     convertToTensorInfo -> convertOrtValueToONNXValue
#     -> Java_ai_onnxruntime_OrtSession_run
#
# This is a hard native abort, not a catchable Dart exception, and it does not
# reproduce in debug builds because those are not minified.
-keep class ai.onnxruntime.** { *; }
-keepclassmembers class ai.onnxruntime.** { *; }
-keepnames class ai.onnxruntime.** { *; }

# Anything the native side reaches through JNI must keep its native methods.
-keepclasseswithmembernames class * {
    native <methods>;
}

# flutter_onnxruntime's platform channel wrapper.
-keep class com.masicai.flutter_onnxruntime.** { *; }
