# Keep JNI bridge methods called from native C++ (lumora_jni.cpp)
-keep class com.example.lumora.camera.LumoraNativeBridge {
    *;
}

# ML Kit (face mesh) finds its parts by name and calls into Java from native code. Without
# these rules release builds find no faces, with nothing but a warning in the log.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mediapipe.** { *; }
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite { <fields>; }
-dontwarn com.google.mediapipe.**
