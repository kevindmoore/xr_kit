# Jetpack XR SceneCore 1.0.0 references the Android XR system extensions
# library (com.android.extensions.xr). That library ships on XR devices, not
# in the APK, so R8 cannot see it and fails release builds without this rule.
-dontwarn com.android.extensions.xr.**
