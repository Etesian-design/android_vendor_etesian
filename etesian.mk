# Etesian (Nokia N9) experience on top of LineageOS.
PRODUCT_PACKAGES += \
    EtesianLauncher \
    EtesianSettings

# Framework settings: Etesian as the Recents provider.
PRODUCT_PACKAGES += \
    FrameworksEtesianOverlay


# Free fonts for Settings > Display > Font: Fira Sans and Ubuntu Sans (vendor/etesian/fonts).
PRODUCT_PACKAGES += \
    FiraSans-Light.ttf FiraSans-Regular.ttf FiraSans-Medium.ttf FiraSans-Bold.ttf \
    UbuntuSans-VF.ttf \
    FontFiraSansOverlay FontUbuntuSansOverlay

# Optional: the user's own N9 font and tones, if imported (n9-files/import.sh).
-include vendor/harmattan-n9/n9.mk

# Etesian's own interface sounds and tones (sounds/tones.py): always there, under their own names;
# the defaults (launcher N9Defaults.kt) and touch sounds use them when the N9's were not imported.
PRODUCT_COPY_FILES += \
    $(foreach f,$(notdir $(wildcard vendor/etesian/sounds/ui/*.wav)),vendor/etesian/sounds/ui/$(f):$(TARGET_COPY_OUT_PRODUCT)/media/audio/ui/etesian/$(f)) \
    vendor/etesian/sounds/tones/Etesian.ogg:$(TARGET_COPY_OUT_PRODUCT)/media/audio/ringtones/Etesian.ogg \
    vendor/etesian/sounds/tones/Etesian_message.ogg:$(TARGET_COPY_OUT_PRODUCT)/media/audio/notifications/Etesian_message.ogg \
    vendor/etesian/sounds/tones/Etesian_mail.ogg:$(TARGET_COPY_OUT_PRODUCT)/media/audio/notifications/Etesian_mail.ogg \
    vendor/etesian/sounds/tones/Etesian_calendar.ogg:$(TARGET_COPY_OUT_PRODUCT)/media/audio/notifications/Etesian_calendar.ogg \
    vendor/etesian/sounds/tones/Etesian_dawn.ogg:$(TARGET_COPY_OUT_PRODUCT)/media/audio/alarms/Etesian_dawn.ogg
ifeq ($(wildcard vendor/harmattan-n9/ui/static_press.wav),)
PRODUCT_PACKAGES += \
    EtesianSoundsOverlay
endif

# Etesian boot animation (bootanimation/README.md): the N9 motion with our own wordmark and
# redrawn background. Set after n9.mk so it replaces the Nokia one.
# Drawn at the screen's own size: 1080x2160 for the Pro1-X, 1440x3120 (the OnePlus 7 Pro) otherwise.
ifeq ($(TARGET_SCREEN_WIDTH),1080)
TARGET_BOOTANIMATION := vendor/etesian/bootanimation/bootanimation.zip
else
TARGET_BOOTANIMATION := vendor/etesian/bootanimation/bootanimation-1440x3120.zip
endif

# Over-the-air updates: the Updater (Settings > System > Updater) reads Etesian's feed, not LineageOS's. Each release writes
# <device>.json to the ota branch (ci/ota-json.sh, .github/workflows/release.yml); the zips stay on the GitHub release.
# Served from raw.githubusercontent.com because the Updater follows no redirects when it asks for the feed.
PRODUCT_SYSTEM_EXT_PROPERTIES += \
    lineage.updater.uri=https://raw.githubusercontent.com/Etesian-design/android_vendor_etesian/ota/{device}.json

# Etesian's own version (the release's, from ci/release.sh; "dev" for a local build). The Updater and About phone show it
# first, LineageOS's version under it.
PRODUCT_SYSTEM_PROPERTIES += \
    ro.etesian.version=$(if $(ETESIAN_VERSION),$(ETESIAN_VERSION),dev)

# Etesian's apps as released on GitHub, with the Etesian app key's signature, so that the Store updates them between ROM
# releases (apps/apps.lock, downloaded by apps/fetch.sh). They take the place of LineageOS's Messaging, Etar, Contacts and
# Jelly.
PRODUCT_PACKAGES += \
    EtesianStore \
    EtesianFeeds \
    EtesianMessaging \
    EtesianCalendar \
    EtesianContacts \
    EtesianBrowser \
    etesian-released-apps.xml

# Etesian Companion: the Cloud Companion account (Settings → Accounts) and the phone's one connection to it.
PRODUCT_PACKAGES += \
    EtesianCompanion

# Meeye icons by YeyeBBC (CC BY-NC 4.0), the launcher's default icon pack (meeye/fetch.sh)
ifneq ($(wildcard vendor/etesian/meeye/Meeye.apk),)
PRODUCT_PACKAGES += \
    Meeye
endif

# Clock's alarm permissions, granted with the ROM (permissions/default-permissions_com.android.deskclock.xml)
PRODUCT_PACKAGES += \
    default-permissions_com.android.deskclock.xml

# Contacts' notifications (how far an import is), without asking on its first start
PRODUCT_PACKAGES += \
    default-permissions_com.bompotis.etesian.contacts.xml

# Build-time string fixes, above LineageOS's translations (vendor/crowdin/overlay): the first overlay in the list wins,
# and this file is read after LineageOS's common.mk added crowdin's, so ours goes in front.
PRODUCT_PACKAGE_OVERLAYS := vendor/etesian/overlay-strings $(PRODUCT_PACKAGE_OVERLAYS)
# Built into the apps, like crowdin's (a runtime overlay would lose to the built-in translation).
PRODUCT_ENFORCE_RRO_EXCLUDED_OVERLAYS += vendor/etesian/overlay-strings

# Glance: news and search across the phone, built from its own repo (manifest/etesian.xml fetches it)
PRODUCT_PACKAGES += \
    EtesianGlance

# N9 Mail (prebuilt from vendor/etesian/mail/build-mail.sh)
ifneq ($(wildcard vendor/etesian/mail/EtesianMail.apk),)
PRODUCT_PACKAGES += \
    EtesianMail
endif

# Etesian Shield: ad and tracker blocking in the system resolver (system/netd patch), off until the user turns it on
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += vendor/etesian/sepolicy/private
PRODUCT_COPY_FILES += vendor/etesian/sepolicy/etesian_shield.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/etesian_shield.rc
PRODUCT_PACKAGES += EtesianShield
