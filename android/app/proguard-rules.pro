# Leaves debug log lines, the app's and its packages', out of releases. Warnings
# and errors stay. Flutter's build picks this file up by its name.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
}
