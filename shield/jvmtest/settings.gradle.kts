// Shield's plain-JVM logic (shield/src/.../ip), tested off the phone: ../../launcher/gradlew -p shield/jvmtest test
pluginManagement { repositories { gradlePluginPortal(); mavenCentral() } }
dependencyResolutionManagement { repositories { mavenCentral() } }
rootProject.name = "shield-jvmtest"
