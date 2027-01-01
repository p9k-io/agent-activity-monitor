/// The programs of macOS that work without being seen.
extension ProgramCatalog {
  // MARK: Network

  static let network: [Entry] = [
    service(
      "mDNSResponder", "Finds the addresses of websites and of devices on your network.",
      busyWhen: "many connections are opened", lost: "Websites stall for a moment."),
    service(
      "configd", "Keeps the network settings of this Mac and tells apps when they change.",
      busyWhen: "the Mac joins or leaves a network", lost: "The network may drop for a moment."),
    service(
      "airportd", "Runs the Wi-Fi of this Mac.", busyWhen: "it looks for networks",
      lost: "Wi-Fi may drop for a moment."),
    service(
      "com.apple.DriverKit-AppleBCMWLAN", "Usually drives the Wi-Fi chip of this Mac.",
      busyWhen: "a lot of data moves over Wi-Fi", lost: "Wi-Fi may drop for a moment."),
    service("WiFiAgent", "Helps to run the Wi-Fi of this Mac."),
    service(
      "nesessionmanager", "Starts and stops VPN connections and other additions to the network.",
      lost: "VPN connections may drop."),
    service(
      "nsurlsessiond", "Downloads and uploads for apps in the background.",
      busyWhen: "an app moves large files", lost: "Transfers in progress pause."),
    service(
      "apsd", "Receives push notifications from Apple for apps.",
      lost: "Push notifications are late."),
    service("wifip2pd", "Sets up direct Wi-Fi connections to devices near this Mac."),
    service(
      "WirelessRadioManagerd", "Keeps Wi-Fi, Bluetooth and other radios from disturbing each other."
    ),
    service("nehelper", "Keeps the settings of VPNs and other additions to the network."),
    service(
      "neagent",
      "Runs what apps add to the network, such as VPN connections and content filters.",
      lost: "VPN connections may drop."),
    service("networkserviceproxy", "Usually runs iCloud Private Relay."),
    Entry(
      "nettop", "Shows the network connections of this Mac and how much goes through each.",
      lost: "Whoever asked for them gets no answer."),
  ]

  // MARK: iCloud, devices and sharing

  static let devices: [Entry] = [
    service(
      "bird", "Keeps the documents in your iCloud Drive in sync.",
      busyWhen: "many documents change", lost: "Syncing pauses."),
    service(
      "cloudd", "Moves the data of apps to and from iCloud.", busyWhen: "a lot is synced",
      lost: "Syncing pauses."),
    service(
      "bluetoothd",
      "Usually runs the Bluetooth connections to keyboards, mice, headphones and other devices.",
      busyWhen: "many devices are connected", lost: "Devices disconnect for a moment."),
    service(
      "rapportd", "Connects nearby Apple devices, for example to hand over phone calls.",
      busyWhen: "other Apple devices are near", lost: "Handing over pauses."),
    service(
      "sharingd", "Runs AirDrop, Handoff, Instant Hotspot and access to shared computers.",
      busyWhen: "something is sent over AirDrop", lost: "A transfer over AirDrop stops.",
      again: atOnce),
    service(
      "AMPDeviceDiscoveryAgent", "Notices when an iPhone, iPad or iPod is connected.",
      busyWhen: "a device is connected", lost: "Syncing with that device stops."),
    service(
      "usbmuxd", "Talks to iPhones and iPads over USB and Wi-Fi.",
      busyWhen: "a device is synced or used for development",
      lost: "Connections to devices break off."),
    service(
      "contactsd", "Manages your contacts and lets apps read them.",
      busyWhen: "contacts are synced", lost: "The current sync stops."),
    service(
      "calaccessd", "Lets apps read your calendars and reminds you of events.",
      busyWhen: "calendars are synced", lost: "Calendars pause."),
    service(
      "callservicesd", "Keeps track of phone and video calls.", busyWhen: "there is a call",
      lost: "A call in progress may end."),
    service(
      "identityservicesd",
      "Usually connects this Mac to iMessage, FaceTime and similar services of Apple."),
    service(
      "imagent", "Usually sends and receives messages for the app Messages.",
      busyWhen: "messages are synced", lost: "Messages are late."),
    service(
      "MobileDeviceUpdater",
      "Usually updates what this Mac needs to connect to an iPhone or iPad."),
    service("nearbyd", "Measures by radio where other devices near you are."),
    service("findmydeviced", "Runs Find My Mac."),
    service("homed", "Controls the accessories in your home.", lost: "Accessories stop reacting."),
    service(
      "locationd", "Finds out where this Mac is, and which apps may know it.",
      lost: "Apps wait for the location."),
    service(
      "com.apple.geod", "Usually loads maps and finds addresses for apps.",
      busyWhen: "an app shows a map"),
    service(
      "searchpartyd", files: ["searchpartyd", "searchpartyuseragent"],
      "Usually finds devices and things through the Find My network."),
    service("findmylocateagent", "Usually tells the app Find My where people and things are."),
    service(
      "com.apple.iCloudHelper", "Usually signs macOS and its apps in to your iCloud account."),
    service("familycircled", "Usually looks after Family Sharing."),
    service("dataaccessd", "Syncs your calendars with calendar servers."),
    service("postersyncd", "Syncs the posters and other pictures of your contacts."),
    service(
      "contactsdonationagent",
      "Remembers email addresses, phone numbers and places you used lately and suggests them again."
    ),
    service(
      "IMDPersistenceAgent", "Usually stores the conversations of the app Messages on this Mac."),
    service("CMFSyncAgent", "Usually keeps the list of people you blocked in sync."),
    service(
      "CallHistorySyncHelper",
      "Usually keeps the list of your calls in sync with your other devices."),
  ]

  // MARK: Siri and suggestions

  static let suggestions: [Entry] = [
    service("assistantd", "Runs Siri.", busyWhen: "you talk to Siri", lost: "Siri stops."),
    service(
      "siriactionsd", "Runs and syncs the shortcuts you made in the Shortcuts app.",
      busyWhen: "a shortcut runs", lost: "Shortcuts that are running stop."),
    service(
      "SetStoreUpdateService",
      "Usually records content and activity from apps for Siri suggestions and search.",
      busyWhen: "titles change all the time, as those of terminal tabs with AI agents do",
      lost: "One record may be missing."),
    service(
      "duetexpertd", "Powers the personal suggestions macOS makes to you.",
      busyWhen: "it learns your habits", lost: "Suggestions pause."),
    service(
      "triald", files: ["triald", "triald_system"],
      "Usually fetches settings and trial features that Apple switches on remotely.",
      busyWhen: "it downloads something", lost: "Nothing you would notice."),
    service(
      "suggestd",
      "Reads mail, messages and other content to suggest contacts, events and words.",
      busyWhen: "new mail arrives", lost: "Suggestions pause."),
    service(
      "knowledge-agent", "Usually records how you use the Mac so that it can make suggestions.",
      lost: "Nothing is recorded until it is back."),
    service(
      "intelligenceplatformd",
      "Builds an on-device map of you and your content for Apple's features.",
      busyWhen: "there is new content", lost: "Some of its work is done again."),
    service(
      "coreduetd",
      "Usually coordinates background work and Apple device features based on your habits.",
      lost: "Suggestions pause."),
    service(
      "liveactivitiesd", "Usually keeps Live Activities up to date, such as a running timer.",
      lost: "Live Activities pause."),
    service("linkd", "Lets Siri and Shortcuts work with apps."),
    service("siriknowledged", "Usually keeps what Siri has learned."),
    service(
      "BiomeAgent", "Usually passes on what happens in apps to the features that learn from it."),
    service("routined", "Learns which places you visit and when you may go there again."),
  ]

  // MARK: Logs and reports

  static let reports: [Entry] = [
    service(
      "logd", "Collects and stores the log messages of macOS and apps.",
      busyWhen: "a program logs a lot", lost: "Messages are missing until it is back.",
      again: atOnce),
    service(
      "syslogd", "Receives log messages of programs and stores them.",
      busyWhen: "a program logs a lot", lost: "Messages are missing until it is back."),
    service(
      "ReportCrash", "Writes a report to disk when an app crashes.",
      busyWhen: "an app crashes again and again", lost: "The current report is missing."),
    service(
      "spindump", "Writes a report when a frozen app is force quit.", busyWhen: "an app froze",
      lost: "The current report is missing."),
    service(
      "coresymbolicationd",
      "Keeps a lookup table that makes crash and performance reports readable.",
      busyWhen: "apps crash or are measured", lost: "The table is built again."),
    service(
      "analyticsd", "Collects diagnostics and usage data, if you agreed to it.",
      lost: "Nothing you would notice."),
    service(
      "diagnostics_agent",
      "Collects diagnostics from time to time and sends them to Apple, if you agreed to it.",
      lost: "Nothing you would notice."),
    service(
      "PerfPowerServices",
      "Usually collects figures about the speed and the power use of this Mac.",
      lost: "Some figures are missing."),
    service(
      "symptomsd", "Usually watches the network and other parts of macOS for problems.",
      lost: "Nothing you would notice."),
    service(
      "systemstats", "Keeps figures about how much power this Mac uses.",
      lost: "Some figures are missing."),
    service(
      "sysmond",
      "Usually collects figures about running processes for tools such as Activity Monitor.",
      busyWhen: "such a tool is open", lost: "The figures pause."),
    service("logd_helper", "Helps to store the log messages of macOS and apps."),
    service(
      "diagnosticd", "Passes on log messages the moment they are written, for example to Console.",
      busyWhen: "somebody follows the log"),
    service(
      "ReportMemoryException", "Writes a report when a program used more memory than it may.",
      lost: "The current report is missing."),
    service(
      "Problem Reporter",
      "Usually says that an app quit unexpectedly and offers to send a report to Apple."),
  ]

  // MARK: Services

  static let services: [Entry] = [
    service(
      "runningboardd", "Keeps track of which apps must stay running and which may pause.",
      busyWhen: "many apps start"),
    service(
      "launchservicesd", "Keeps track of the apps that are open.", busyWhen: "many apps start"),
    service(
      "lsd", "Usually knows which app opens which kind of file or link.",
      busyWhen: "apps are installed", lost: "Its manual says that it must not be ended."),
    service(
      "coreservicesd", "Provides basic services that most apps rely on.",
      busyWhen: "many apps start", lost: "Its manual says that it must not be ended."),
    service(
      "sharedfilelistd", "Keeps the lists of recent and favourite documents, apps and disks."),
    service(
      "dasd", "Usually decides when background work runs, so that it does not get in your way."),
    service(
      "softwareupdated", "Finds, downloads and installs macOS updates.",
      busyWhen: "an update is in progress",
      lost: "The update breaks off. Never end it while one is in progress."),
    service(
      "mobileassetd",
      "Usually downloads additions to macOS, such as voices, fonts and dictionaries.",
      busyWhen: "it downloads something", lost: "The download starts again later."),
    service(
      "installd", "Installs packages of software.", busyWhen: "something is installed",
      lost: "The installation breaks off."),
    service(
      "backupd", "Makes your Time Machine backups.", busyWhen: "a backup runs",
      lost: "The current backup stops."),
    service("backupd-helper", "Plans your Time Machine backups and starts them."),
    service(
      "distnoted", "Passes short notices between running apps.",
      busyWhen: "an app sends too many of them", lost: "Notices are missing until it is back.",
      again: atOnce),
    service(
      "notifyd", "Passes small system notices between processes.",
      busyWhen: "many notices are sent", lost: "Notices are missing until it is back."),
    service(
      "cfprefsd", "Reads and saves the settings of macOS and apps.",
      busyWhen: "an app saves its settings all the time",
      lost: "The last changes of settings may be missing."),
    service(
      "pboard", "Holds what you copied until you paste it.", lost: "What you copied may be gone."),
    service("timed", "Keeps the clock of this Mac accurate."),
    service("powerd", "Applies your energy settings, such as when the Mac goes to sleep."),
    service(
      "kernelmanagerd", "Loads extensions of the core of macOS.", busyWhen: "the Mac starts"),
    service(
      "UserEventAgent", "Watches for events in the system that other programs of macOS wait for."),
    service(
      "containermanagerd", "Manages the separate folders in which apps keep their own data.",
      busyWhen: "apps are installed or removed"),
    service("pkd", "Manages the extensions that apps bring along."),
    service(
      "deleted", files: ["deleted", "deleted_helper"],
      "Makes room on a full disk by having macOS and apps delete what they can do without.",
      busyWhen: "the disk is nearly full"),
    service("smd", "Sets up the helpers that apps want to have started by themselves."),
    service(
      "backgroundtaskmanagementd",
      "Keeps the list of what may start at login or run in the background."),
    service("clocksyncd", "Manages sources of exact time and lets apps use them."),
    service("thermalmonitord", "Usually watches how hot this Mac gets."),
    service("ScreenTimeAgent", "Runs Screen Time."),
    service("UsageTrackingAgent", "Watches the limits you set in Screen Time."),
    service("studentd", "Runs Classroom for students. It can be there without any class."),
    service(
      "caffeinate", "Keeps this Mac from going to sleep, usually while another command runs.",
      lost: "The Mac may go to sleep.", again: nil),
    service(
      "login", "Opens the login session behind a terminal tab.",
      lost: "That terminal tab closes.", again: nil),
  ]

  // MARK: Web pages and virtual computers

  static let web: [Entry] = [
    service(
      "WebKit", part: "page",
      files: [
        "com.apple.WebKit.WebContent", "com.apple.WebKit.WebContent.CaptivePortal",
        "com.apple.WebKit.WebContent.EnhancedSecurity", "com.apple.WebKit.WebContent.Development",
      ], "Runs one web page for Safari or another app that shows web content.",
      busyWhen: "the page does a lot", lost: "Text typed into the page may be lost."),
    service(
      "WebKit", part: "graphics", files: ["com.apple.WebKit.GPU"],
      "Draws web graphics and plays video for Safari and other apps.",
      busyWhen: "a page plays a video or shows moving graphics",
      lost: "Videos may start over."),
    service(
      "WebKit", part: "network", files: ["com.apple.WebKit.Networking"],
      "Loads and stores web data for Safari and other apps.",
      busyWhen: "something is downloaded", lost: "Downloads in progress stop."),
    service(
      "Virtual machine", files: ["com.apple.Virtualization.VirtualMachine"],
      "Usually runs a whole virtual computer, for example the Linux inside Docker Desktop.",
      busyWhen: "something in it works, which can be a container that an earlier command started",
      lost: "Everything that runs in it stops.", again: nil),
  ]
}
