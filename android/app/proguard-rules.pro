# Text recognition finds its parts by name and creates them with an empty
# constructor. Without this rule release builds lose those, and nothing is read.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
