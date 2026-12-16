# ML Kit text recognition: only the Latin model is bundled; the plugin also
# references the other script models, which are not included.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Camera (CameraX plugin) and ML Kit face detection are called through
# generated bridges; keep them whole so the release build behaves like debug.
-keep class io.flutter.plugins.camerax.** { *; }
-keep class androidx.camera.** { *; }
-keep class com.google_mlkit_face_detection.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google.mlkit.vision.face.** { *; }
