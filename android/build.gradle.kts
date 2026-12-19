val useCnMirror = System.getenv("USE_CN_MIRROR") == "1"

allprojects {
    repositories {
        if (useCnMirror) {
            maven("https://maven.aliyun.com/repository/google")
            maven("https://maven.aliyun.com/repository/public")
            maven("https://storage.flutter-io.cn/download.flutter.io")
        }
        google()
        mavenCentral()
    }
}

if (useCnMirror) {
    subprojects {
        afterEvaluate {
            repositories.removeIf { repo ->
                repo is MavenArtifactRepository &&
                    (repo.url.toString().contains("dl.google.com") ||
                        repo.url.toString().contains("repo.maven.apache.org"))
            }
            repositories {
                maven("https://maven.aliyun.com/repository/google")
                maven("https://maven.aliyun.com/repository/public")
                google()
                mavenCentral()
            }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

// 部分 Flutter 插件自带 compileSdk 34，与依赖的 36 版本冲突，这里统一提升。
// 必须放在 evaluationDependsOn(":app") 之前，否则插件模块已被提前读取。
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            extensions.findByName("android")?.withGroovyBuilder {
                "compileSdkVersion"(36)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
