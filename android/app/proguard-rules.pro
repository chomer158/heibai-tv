# Flutter 引擎引用了 Play Core 的按需分发（deferred components）类，本项目没接入，
# R8 全模式下缺类会直接报错，这里声明允许缺失。
-dontwarn com.google.android.play.core.**

# Flutter 引擎与插件入口由反射/清单加载，保留原名。
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# 保留泛型签名与注解，避免 JSON / 平台通道相关反射失效。
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes InnerClasses
-keepattributes EnclosingMethod

# 去掉所有 Log 调用里的调试字符串，减少逆向时的线索。
-assumenosideeffects class android.util.Log {
    public static *** d(...);
    public static *** v(...);
    public static *** i(...);
}

# MLKit 翻译模块走反射，必须整包保留。
-keep class com.google_mlkit_translation.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_translate.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
