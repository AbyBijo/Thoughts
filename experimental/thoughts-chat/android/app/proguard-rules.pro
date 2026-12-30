# Thoughts release shrinking rules.
# Flutter embedding + AndroidX ship their own consumer R8 rules;
# these are conservative keeps for the app's own entry points.
# MethodChannel names are plain strings (no reflection), and Dart
# code is AOT-compiled/tree-shaken by Flutter, not R8.

# App activity (also referenced from the manifest).
-keep class com.thoughts.chat.MainActivity { *; }

# Keep line numbers for readable release stack traces.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
