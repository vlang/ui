# ui2 on Android: Java classes

`core/audio.v` plays audio on Android through the classes in `java/io/v/ui2`.
An application that uses it:

1. Ships them with its own Java sources, for example by copying
   `android/java/io/v/ui2` into the `src` directory of its vab package
   overrides.
2. Calls `io.v.ui2.AudioPlayer.init(this)` from its activity's `onCreate`,
   after the library holding the V code is loaded, and
   `io.v.ui2.AudioPlayer.release()` from `onDestroy`.
3. Declares the playback service and its permissions in `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

<service android:name="io.v.ui2.AudioService"
	android:foregroundServiceType="mediaPlayback"
	android:exported="false" />
```

The media notification uses the application's `ic_notification` drawable as
its status bar icon when there is one. Its labels come from
`ui2.audio_set_labels`.
