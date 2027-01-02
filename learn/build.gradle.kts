// Hai app nhỏ cho Google TV, mỗi app mở đúng một trang trên GitHub Pages:
//   stars = Sao băng từ vựng (index.html), video = học tiếng Anh qua video (video.html)
// Không phải màn hình chính, không có dịch vụ chạy nền: chỉ chạy khi người dùng mở.
plugins { id("com.android.application") }

val dashboardUrl = (project.findProperty("dashboardUrl") as String?)
    ?: "https://nguyenanhdungcontact.github.io/tv-dashboard/"

android {
    namespace = "dev.tvdash.learn"
    compileSdk = 34

    defaultConfig {
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
        buildConfigField("String", "BASE_URL", "\"$dashboardUrl\"")
    }

    flavorDimensions += "page"
    productFlavors {
        create("stars") {
            dimension = "page"
            applicationId = "dev.tvdash.stars"
            buildConfigField("String", "PAGE", "\"index.html\"")
        }
        create("video") {
            dimension = "page"
            applicationId = "dev.tvdash.video"
            buildConfigField("String", "PAGE", "\"video.html\"")
        }
    }

    // Cùng khóa cố định với app cũ để bản build sau cài đè được lên bản trước.
    signingConfigs {
        create("tvdash") {
            storeFile = file("../app/tvdash.keystore")
            storePassword = "tvdash123"
            keyAlias = "tvdash"
            keyPassword = "tvdash123"
        }
    }
    buildTypes {
        getByName("release") { signingConfig = signingConfigs.getByName("tvdash") }
    }

    buildFeatures { buildConfig = true }
    lint { checkReleaseBuilds = false }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
