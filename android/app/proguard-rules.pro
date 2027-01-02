# Keeps the names of classes and methods, so that a problem report says where it
# happened. What nobody uses is still left out.
-dontobfuscate

# What reads receipts is called from native code.
-keep class ai.onnxruntime.** { *; }
