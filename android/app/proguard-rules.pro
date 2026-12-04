# Flutter and the Android plugins retain their own consumer rules. Keep the
# Java/Kotlin entry points used by Android through manifests and JNI lookups.
-keep class com.slnews.mobile.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Kotlin metadata is read by reflection in the notification, passkey and Clerk
# plugin stacks.
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class kotlin.Metadata { *; }

# Flutter embeds deferred-component hooks for the Play Store, but this app does
# not enable deferred components or ship the optional Play Core classes.
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
