/// What the programs of macOS are for, by the names of their files.
///
/// Most sentences come from the manual pages and from Apple's support pages. About some programs
/// Apple says nothing. Their sentences tell what is commonly understood and begin with "Usually".
extension ProgramCatalog {
  static let systemPrograms: [Entry] = [
    screen, windows, files, media, security, network, devices, suggestions, reports, services, web,
  ].flatMap { $0 }

  static let whenNeeded = "macOS starts it again when it needs it"
  /// For what launchd is told to keep running.
  static let atOnce = "macOS starts it again at once"

  /// A program that macOS starts by itself, `again` too, unless nobody knows whether it does.
  static func service(
    _ name: String, part: String? = nil, files: [String]? = nil, _ summary: String,
    busyWhen: String? = nil, lost: String? = nil, again: String? = whenNeeded
  ) -> Entry {
    Entry(
      name, part: part, files: files, summary, busyWhen: busyWhen, lost: lost, startsAgain: again,
      comesBack: again == nil ? nil : .byItself)
  }

  // MARK: Screen

  private static let screen: [Entry] = [
    service(
      "launchd",
      "The first process. It starts and supervises background programs for macOS and every user.",
      busyWhen: "many programs start", again: nil),
    service(
      "WindowServer", "Draws every window on screen and passes clicks and keystrokes to apps.",
      busyWhen: "many windows are open or something on screen moves",
      lost: "Usually every open app closes with it."),
    service(
      "loginwindow", "Runs your login session, including log out, restart and Force Quit.",
      lost: "Usually you are logged out, and every open app closes.", again: nil),
    service(
      "Dock", "Shows the Dock with your apps, folders and Trash.",
      busyWhen: "something in it moves", lost: "The Dock disappears for a moment."),
    service(
      "Finder", "Shows the desktop, your folders and your files.",
      busyWhen: "it copies files or shows a large folder",
      lost: "Its windows close, and a copy in progress stops."),
    service(
      "ControlCenter",
      """
      Shows the controls in the menu bar, such as Wi-Fi and sound. It may also hold ports 5000 \
      and 7000; to free them, switch off AirPlay Receiver in System Settings.
      """,
      lost: "The controls disappear for a moment."),
    service(
      "SystemUIServer", "Shows some of the items in the menu bar.",
      lost: "Those items disappear for a moment."),
    service(
      "AirPlay Receiver",
      """
      Lets other Apple devices play on this Mac. It holds ports 5000 and 7000; to free them, \
      switch off AirPlay Receiver in System Settings.
      """, busyWhen: "something plays on this Mac",
      lost: "Whatever another device plays here stops."),
    service(
      "NotificationCenter", "Shows the notifications of macOS and apps.",
      busyWhen: "many notifications arrive", lost: "The notifications on screen disappear.",
      again: atOnce),
    service(
      "usernoted", "Takes the notifications of apps and passes them on to be shown.",
      busyWhen: "many notifications arrive", lost: "Notifications pause."),
    service(
      "WallpaperAgent", "Usually draws the picture or video behind your desktop.",
      busyWhen: "the wallpaper moves", lost: "The desktop flickers for a moment."),
    service(
      "chronod", "Usually keeps desktop and Notification Center widgets up to date.",
      busyWhen: "you use many widgets", lost: "Widgets pause."),
    service(
      "corebrightnessd", "Runs Night Shift, which makes the colours of the screen warmer at night.",
      lost: "The colours of the screen may change for a moment."),
    service(
      "hidd", "Usually passes what you type, click and swipe to macOS.",
      busyWhen: "you type or move the pointer", lost: "The keyboard and the pointer may stall."),
    service(
      "MenuBarAgent", "Runs the menu bar.", lost: "The menu bar disappears for a moment."),
    Entry(
      "Activity Monitor", "Shows what runs on this Mac and how much it uses.",
      busyWhen: "its window is open, because it measures every process"),
  ]

  // MARK: Windows and questions of macOS

  private static let windows: [Entry] = [
    service("WindowManager", "Usually arranges windows, for example in Stage Manager."),
    service(
      "UniversalControl", "Lets one keyboard and mouse work on several Macs and iPads.",
      lost: "The other devices stop reacting to them."),
    service(
      "CoreServicesUIAgent",
      "Usually asks what to do when an app or a file is opened for the first time."),
    service(
      "universalAccessAuthWarn",
      "Usually asks whether an app may record the screen or control this Mac."),
    service("CoreLocationAgent", "Asks whether an app may know where you are."),
    service("SoftwareUpdateNotificationManager", "Shows messages about updates of macOS."),
    service(
      "UserNotificationCenter",
      "Usually shows messages and questions of programs that have no window."),
    service("AppleIDSettings", "Usually shows the settings of your Apple Account."),
    service(
      "AccessibilityVisualsAgent", "Draws the accessibility features that you see on screen."),
    service(
      "AXVisualSupportAgent",
      "Usually shows accessibility features on screen, such as Hover Text."),
    service("AccessibilityUIServer", "Usually shows the controls of accessibility features."),
    service("universalaccessd", "Provides the accessibility features of macOS."),
    service(
      "storeuid",
      "Usually shows windows of the App Store and the progress of checking a download."),
    service(
      "ShortcutsViewService", "Usually shows the questions and results of running shortcuts.",
      busyWhen: "a shortcut runs"),
    service("MediaRemoteUIService", "Usually shows the controls for what is playing."),
    service(
      "MacInCallService", "Usually shows the controls of a phone or video call.",
      busyWhen: "there is a call"),
    service(
      "com.apple.appkit.xpc.openAndSavePanelService",
      "Usually shows the windows in which you open and save files.",
      lost: "Such a window closes."),
    service("QuickLookUIService", "Usually shows previews of files."),
    service(
      "TextInputMenuAgent",
      "Usually shows the menu in which you choose the language of the keyboard."),
    service("TextInputSwitcher", "Usually switches the language of the keyboard."),
    service(
      "CursorUIViewService",
      "Usually shows the small signs beside the text cursor, such as the one for Caps Lock."),
    service("AppleSpell", "Usually checks the spelling of what you type."),
    service("fontd", "Makes fonts available to apps.", busyWhen: "fonts are installed"),
    service(
      "iconservicesagent", "Prepares the icons of apps and files to be shown.",
      busyWhen: "a folder with many different files is opened"),
  ]

  // MARK: Files and search

  private static let files: [Entry] = [
    service(
      "Spotlight", part: "index", files: ["mds"],
      "Answers Spotlight searches and manages the index of your files.",
      busyWhen: "many files are new or changed, for example after an update of macOS",
      lost: "A search in progress stops.", again: atOnce),
    service(
      "Spotlight", part: "index storage", files: ["mds_stores"],
      "Usually keeps the Spotlight search index stored on disk.",
      busyWhen: "many files are new or changed, for example after an update of macOS",
      lost: "What it is writing now is written again later."),
    service(
      "Spotlight", part: "file reader", files: ["mdworker", "mdworker_shared"],
      "Reads new and changed files so that Spotlight can find them.",
      busyWhen: "many files are new or changed", lost: "Nothing. The files are indexed later."),
    service(
      "Spotlight", part: "bulk import", files: ["mdbulkimport"],
      "Usually adds large batches of items to the Spotlight index.",
      busyWhen: "an app adds many items at once", lost: "The current batch stops."),
    service(
      "Spotlight", part: "app content", files: ["corespotlightd"],
      "Usually keeps the search index for content inside apps, such as notes and mail.",
      busyWhen: "apps have new content", lost: "The current update stops."),
    service(
      "spotlightknowledged",
      files: [
        "spotlightknowledged", "spotlightknowledged.updater", "spotlightknowledged.importer",
      ], "Usually works out topics and meaning in indexed content to improve search.",
      busyWhen: "new content was indexed", lost: "Nothing that lasts."),
    service(
      "fseventsd", "Keeps a record of file changes and tells the apps that asked.",
      busyWhen: "many files change, as in a build, an installation or a sync",
      lost: "Apps may miss changes until it is back.", again: atOnce),
    service(
      "fileproviderd", "Connects cloud drives, such as iCloud Drive, to Finder and other apps.",
      busyWhen: "many files in a cloud drive change", lost: "Syncing pauses."),
    service(
      "FPCKService", "Usually checks the folders of cloud drives for errors.",
      busyWhen: "the folder of a cloud drive is large", lost: "The current check stops."),
    service(
      "diskimagesiod", "Handles opened disk images, such as .dmg files.",
      busyWhen: "a large image is read", lost: "Disk images that are open may fail."),
    service(
      "diskarbitrationd", "Notices connected disks, opens them and tells apps about them.",
      busyWhen: "disks are connected or removed"),
    service(
      "apfsd", "Looks after the volumes of your disks, including encryption and defragmentation."),
    service("fskitd", "Opens disks whose file system is a program of its own."),
    service(
      "com.apple.quicklook.ThumbnailsAgent",
      "Usually makes the small pictures that show what is in a file.",
      busyWhen: "a folder with many new files is opened"),
  ]

  // MARK: Photos, sound, video and AI

  private static let media: [Entry] = [
    service(
      "mediaanalysisd",
      "Usually analyses photos and videos for things such as faces, text and objects.",
      busyWhen: "there are new photos", lost: "Nothing that lasts. It carries on later."),
    service(
      "photoanalysisd",
      "Finds people, scenes and objects in your photo library for Memories and search.",
      busyWhen: "Photos is closed and there are new photos, sometimes for days",
      lost: "Nothing that lasts. It carries on later."),
    service(
      "photolibraryd", "Handles every request to read or change your photo library.",
      busyWhen: "photos are imported or synced",
      lost: "An import or an edit in progress stops."),
    service(
      "cloudphotod", "Keeps your photo library in iCloud in sync.",
      busyWhen: "many photos are new", lost: "Syncing pauses."),
    service(
      "ANECompilerService",
      "Usually prepares AI models to run on the Mac's Neural Engine chip.",
      busyWhen: "a model is used for the first time", lost: "The preparation starts over."),
    service(
      "aned", "Usually passes work from apps to the Mac's Neural Engine chip.",
      busyWhen: "an AI feature is in use", lost: "AI tasks in progress stop."),
    service(
      "modelmanagerd", "Manages AI models on the Mac and the requests sent to them.",
      busyWhen: "an AI feature is in use", lost: "AI requests in progress stop."),
    service(
      "coreaudiod", "Handles all sound going in and out of the Mac.",
      busyWhen: "there is a call or a recording",
      lost: "Usually sound drops out for a moment."),
    service(
      "VTDecoderXPCService", "Usually turns compressed video into pictures for apps.",
      busyWhen: "a video plays", lost: "The video in that app stops."),
    service(
      "VTEncoderXPCService", "Usually compresses video for calls, recordings and screen sharing.",
      busyWhen: "there is a call, a recording or a shared screen",
      lost: "A recording in progress may be lost."),
    service(
      "replayd", "Records or broadcasts what is on screen when an app asks for it.",
      busyWhen: "the screen is recorded or shared", lost: "A recording in progress may be lost."),
    service(
      "mediaremoted", "Usually connects the playback controls with the app that is playing.",
      lost: "The controls stop working for a moment."),
    service(
      "MTLCompilerService", "Usually prepares graphics code to run on the graphics chip.",
      busyWhen: "an app draws something for the first time", lost: "The preparation starts over."),
    service(
      "SpeechSynthesisServerXPC", "Usually turns text into speech.", busyWhen: "text is read out",
      lost: "Reading out stops."),
    service(
      "gamepolicyd", "Watches running games and adjusts the system so that they run well.",
      busyWhen: "a game is running"),
  ]

  // MARK: Security and accounts

  private static let security: [Entry] = [
    service(
      "syspolicyd", "Decides which software may be installed or opened on this Mac.",
      busyWhen: "new or freshly built programs start", lost: "Opening an app waits for it."),
    service(
      "trustd", "Checks the security certificates of websites, apps and services.",
      busyWhen: "many connections are opened", lost: "A connection being opened may fail."),
    service(
      "XprotectService",
      "Usually checks apps against Apple's list of known threats before they open.",
      busyWhen: "an app is new or was changed", lost: "The check starts over."),
    service(
      "XProtect", "Looks for known threats on the Mac from time to time and removes them.",
      busyWhen: "a scan is running", lost: "The current scan stops.",
      again: "macOS starts it again for the next scan"),
    service(
      "xprotectd", "Stops programs that are on Apple's list of known threats.",
      busyWhen: "new programs start", lost: "This protection is missing for a moment.",
      again: atOnce),
    service(
      "amfid", "Checks that programs were not changed since they were signed.",
      busyWhen: "new or freshly built programs start", lost: "Opening a program waits for it."),
    service(
      "opendirectoryd",
      "Looks up user accounts, groups and passwords for macOS and company directories.",
      busyWhen: "many programs start", lost: "Signing in stalls for a moment.", again: atOnce),
    service(
      "tccd",
      "Usually remembers which apps may use your camera, microphone, files and other private data.",
      busyWhen: "apps ask for permissions often", lost: "Apps wait for their permissions."),
    service(
      "securityd", "Guards your keychain and keeps private keys away from other programs.",
      busyWhen: "apps read many passwords or keys", lost: "Apps wait for their passwords."),
    service(
      "secd", "Controls which apps read and change the items in your keychain.",
      busyWhen: "the keychain is synced", lost: "Apps wait for their passwords."),
    service("socketfilterfw", "Runs the firewall of macOS.", busyWhen: "many connections arrive"),
    service("passd", "Manages Apple Pay and Wallet.", lost: "A payment in progress may fail."),
    service(
      "accountsd", "Usually keeps the accounts you added in System Settings.",
      lost: "Apps wait for their accounts."),
    service("akd", "Usually handles signing in with your Apple Account."),
    service(
      "AppSSOAgent",
      "Usually signs you in to the apps and websites of a company or a school."),
    service(
      "dmd", "Usually applies the settings of a company or a school that manages this Mac."),
    service(
      "ManagedClient", "Applies the settings and profiles of a company or a school to this Mac."),
    service(
      "mdmclient", "Takes profiles and commands from the company or school that manages this Mac."),
    service(
      "coreauthd", files: ["coreauthd", "coreautha"],
      "Asks for your fingerprint or password when an app wants to be sure that it is you."),
    service("SecurityAgent", "Shows the window in which macOS asks for your password."),
    service("authd", "Usually decides who may do what only an administrator may."),
    service(
      "sandboxd",
      "Works for the part of macOS that keeps apps to what they may reach, and logs the rest."),
    service("secinitd", "Sets the limits for a program that starts."),
    service(
      "swcd", "Usually checks which websites belong to an app, for its links and your passwords."),
    service(
      "com.apple.Safari.SafeBrowsing.Service",
      "Usually compares websites with lists of dangerous ones for Safari."),
  ]
}
