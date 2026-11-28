# ProGuard/R8 rules para o release da LIVRE.
# Mantém classes do Flutter, plugins usadas e classes próprias visíveis ao
# reflexão/MethodChannel, evitando que o R8 remova ou renomeie código necessário.

# Flutter engine e embedding
-keep class io.flutter.** { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }

# Plugins Flutter usados pela LIVRE
-keep class io.flutter.plugins.go_router.** { *; }
-keep class io.flutter.plugins.permissionhandler.** { *; }
-keep class io.flutter.plugins.google_ml_kit.** { *; }

# Google / ML Kit
-keep class com.google.** { *; }

# AndroidX
-keep class androidx.** { *; }

# Classes próprias da LIVRE (mantém nomes para depuração e MethodChannel)
-keep class ao.libre.fileman.** { *; }

# Preservar nomes de classes usadas por reflexão nativa (MainActivity referenciada no manifesto)
-keepnames class ao.libre.fileman.MainActivity { *; }

# Não otimizar agressivamente bibliotecas de terceiros que usam reflection
-dontwarn io.flutter.**
-dontwarn com.google.**
-dontwarn androidx.**
