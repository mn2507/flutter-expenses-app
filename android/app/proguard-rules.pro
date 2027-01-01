# Text recognition finds its parts by name and creates them with an empty
# constructor. Without this rule release builds lose those, and nothing is read.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }

# Keeps the names of classes and methods, so that a problem report says where it
# happened. What nobody uses is still left out.
-dontobfuscate
