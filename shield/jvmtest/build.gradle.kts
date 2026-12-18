plugins { kotlin("jvm") version "2.2.10" }

kotlin { jvmToolchain(21) }

sourceSets {
    main { kotlin.srcDir("../src/com/bompotis/etesian/shield/ip") }
    test { kotlin.srcDir("src") }
}

dependencies { testImplementation("junit:junit:4.13.2") }
