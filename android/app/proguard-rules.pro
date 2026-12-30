# Receipt scanning uses the Latin text recognizer only. The plugin also refers
# to the optional recognizers for other scripts, which are not bundled.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Text recognition finds its parts by name and creates them with an empty
# constructor. Without this rule release builds lose those, and nothing is read.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
