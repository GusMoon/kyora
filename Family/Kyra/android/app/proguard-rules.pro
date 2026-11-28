# Vosk (la escucha de «Kyra») usa JNA, que carga y enlaza código nativo buscando clases, campos y métodos por su nombre: R8 no debe
# renombrarlos ni quitarlos (si no, la app se cierra al cargar el modelo de voz).
-keep class com.sun.jna.** { *; }
-keep class * extends com.sun.jna.** { *; }
-keepclassmembers class * extends com.sun.jna.** { public *; }
-keep class org.vosk.** { *; }
-dontwarn java.awt.**
-dontwarn com.sun.jna.**

# sherpa-onnx (la voz propia de Kyra) también lo hace desde su código nativo (JNI).
-keep class com.k2fsa.sherpa.onnx.** { *; }
