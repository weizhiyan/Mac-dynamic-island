# Keep kotlinx.serialization models
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** { *** Companion; }
-keepclasseswithmembers class kotlinx.serialization.json.** { kotlinx.serialization.KSerializer serializer(...); }
-keep,includedescriptorclasses class com.zhiyan.dynamicislandremote.data.**$$serializer { *; }
-keepclassmembers class com.zhiyan.dynamicislandremote.data.** { *** Companion; }
-keepclasseswithmembers class com.zhiyan.dynamicislandremote.data.** { kotlinx.serialization.KSerializer serializer(...); }
