# WorkManager worker is instantiated by reflection.
-keep class lk.kavoranews.app.NewsWorker { *; }
-keep class lk.kavoranews.app.HeadlinesWidget { *; }
# flutter_local_notifications (Gson-based scheduled notification cache)
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-dontwarn com.google.android.play.core.**
