package io.v.ui2;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.Icon;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.MediaMetadataRetriever;
import android.media.MediaPlayer;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

// ui2's audio player (core/audio.v): one MediaPlayer, a MediaSession for the
// lock screen, headset buttons and system media controls, and a media
// notification held by AudioService, a media playback foreground service, so
// playback carries on in the background.
//
// The application calls init(context) once, from its activity, and declares
// AudioService in its manifest (android/README.md). V calls the static
// methods below through core/audio_android.h, from any thread. Events go to V
// through nativeEvent on the main thread, outside the lock, so the handler
// can start the next track before playback is torn down: when a track ends
// and the handler loads nothing, the player stops.
public final class AudioPlayer {
	static final int RESUMED = 1;
	static final int PAUSED = 2;
	static final int SEEKED = 3;
	static final int STOPPED = 4;
	static final int NEXT = 5;
	static final int PREVIOUS = 6;
	static final int FINISHED = 7;
	static final int FAILED = 8;

	static final String ACTION_TOGGLE = "io.v.ui2.audio.TOGGLE";
	static final String ACTION_NEXT = "io.v.ui2.audio.NEXT";
	static final String ACTION_PREVIOUS = "io.v.ui2.audio.PREVIOUS";
	static final String ACTION_STOP = "io.v.ui2.audio.STOP";
	static final int NOTIFICATION_ID = 0x75693261;
	private static final String CHANNEL = "ui2_audio";
	private static final AudioAttributes ATTRIBUTES = new AudioAttributes.Builder()
		.setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build();
	private static final Handler main = new Handler(Looper.getMainLooper());

	private static Context context;
	private static MediaPlayer player;
	private static MediaSession session;
	private static AudioFocusRequest focusRequest;
	private static volatile Notification notification;
	private static boolean serviceStarted;
	private static boolean noisyRegistered;
	private static String title = "";
	private static String artist = "";
	private static String artworkPath = "";
	private static Bitmap artwork;
	private static boolean hasNext = true;
	private static boolean hasPrevious = true;
	private static String[] labels = {"Media playback", "Play", "Pause", "Next", "Previous", "Close"};
	private static boolean channelReady;

	private static native void nativeInit();
	private static native void nativeEvent(int kind, int position);

	private AudioPlayer() {}

	public static synchronized void init(Context ctx) {
		context = ctx.getApplicationContext();
		nativeInit();
	}

	// Stops playback, as when the application closes.
	public static void release() {
		command("stop", "", 0);
	}

	private static final AudioManager.OnAudioFocusChangeListener focusListener =
		new AudioManager.OnAudioFocusChangeListener() {
			@Override
			public void onAudioFocusChange(int change) {
				if (change < 0) pauseFromSystem();
			}
		};

	private static final BroadcastReceiver noisy = new BroadcastReceiver() {
		@Override
		public void onReceive(Context ctx, Intent intent) {
			if (AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(intent.getAction())) pauseFromSystem();
		}
	};

	static int command(String action, String path, int value) {
		synchronized (AudioPlayer.class) {
			if (context == null) return 0;
			switch (action) {
				case "available": return 1;
				case "play": return play(path) ? 1 : 0;
				case "stop": stop(); return 0;
			}
			if (player == null) return 0;
			switch (action) {
				case "state": return player.isPlaying() ? 2 : 1;
				case "position": return player.getCurrentPosition();
				case "duration": return player.getDuration();
				case "seek": player.seekTo(value); break;
				case "pause": pause(); break;
				case "resume": return resume() ? 1 : 0;
			}
			refresh();
			return 0;
		}
	}

	static synchronized void nowPlaying(String newTitle, String newArtist, String newArtwork, boolean next,
			boolean previous) {
		title = newTitle;
		artist = newArtist;
		hasNext = next;
		hasPrevious = previous;
		if (!newArtwork.equals(artworkPath)) {
			artworkPath = newArtwork;
			artwork = newArtwork.isEmpty() ? null : BitmapFactory.decodeFile(newArtwork);
		}
		refresh();
	}

	static synchronized void labels(String line) {
		String[] fields = line.split("\t", -1);
		if (fields.length == labels.length) labels = fields;
		channelReady = false;
		refresh();
	}

	// `duration\thas_artwork\ttitle\tartist`, or null when the file is not
	// playable audio.
	static String metadata(String path, String artworkOut, int size) {
		MediaMetadataRetriever reader = new MediaMetadataRetriever();
		try {
			reader.setDataSource(path);
			String duration = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
			long ms = duration != null ? Long.parseLong(duration) : 0;
			if (ms <= 0 || ms > Integer.MAX_VALUE) return null;
			boolean art = !artworkOut.isEmpty() && saveArtwork(reader.getEmbeddedPicture(), artworkOut, size);
			return ms + "\t" + (art ? "1" : "0") + "\t" + field(reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE))
				+ "\t" + field(reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST));
		} catch (Exception exception) {
			return null;
		} finally {
			try {
				reader.release();
			} catch (Exception ignored) {
				// Nothing to free.
			}
		}
	}

	private static String field(String text) {
		return text == null ? "" : text.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ');
	}

	private static boolean saveArtwork(byte[] data, String path, int size) {
		if (data == null) return false;
		BitmapFactory.Options options = new BitmapFactory.Options();
		options.inJustDecodeBounds = true;
		BitmapFactory.decodeByteArray(data, 0, data.length, options);
		int longest = Math.max(options.outWidth, options.outHeight);
		if (longest <= 0) return false;
		options.inSampleSize = 1;
		while (size > 0 && longest / (options.inSampleSize * 2) >= size) options.inSampleSize *= 2;
		options.inJustDecodeBounds = false;
		Bitmap picture = BitmapFactory.decodeByteArray(data, 0, data.length, options);
		if (picture == null) return false;
		try {
			int pictureLongest = Math.max(picture.getWidth(), picture.getHeight());
			if (size > 0 && pictureLongest > size) {
				float scale = (float) size / pictureLongest;
				Bitmap scaled = Bitmap.createScaledBitmap(picture, Math.max(1, Math.round(picture.getWidth() * scale)),
					Math.max(1, Math.round(picture.getHeight() * scale)), true);
				if (scaled != picture) {
					picture.recycle();
					picture = scaled;
				}
			}
			try (FileOutputStream out = new FileOutputStream(path)) {
				return picture.compress(Bitmap.CompressFormat.JPEG, 80, out);
			}
		} catch (IOException exception) {
			new File(path).delete();
			return false;
		} finally {
			picture.recycle();
		}
	}

	private static boolean focus() {
		AudioManager audio = context.getSystemService(AudioManager.class);
		if (Build.VERSION.SDK_INT >= 26) {
			if (focusRequest == null) {
				focusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
					.setAudioAttributes(ATTRIBUTES).setOnAudioFocusChangeListener(focusListener).build();
			}
			return audio.requestAudioFocus(focusRequest) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
		}
		return audio.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
			== AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
	}

	private static void abandonFocus() {
		AudioManager audio = context.getSystemService(AudioManager.class);
		if (Build.VERSION.SDK_INT >= 26) {
			if (focusRequest != null) audio.abandonAudioFocusRequest(focusRequest);
		} else {
			audio.abandonAudioFocus(focusListener);
		}
	}

	private static boolean play(String path) {
		if (player != null) {
			player.release();
			player = null;
		}
		if (!focus()) {
			stop();
			return false;
		}
		MediaPlayer next = new MediaPlayer();
		try {
			next.setAudioAttributes(ATTRIBUTES);
			next.setDataSource(path);
			next.setOnCompletionListener(new MediaPlayer.OnCompletionListener() {
				@Override
				public void onCompletion(MediaPlayer done) {
					ended(done, FINISHED);
				}
			});
			next.setOnErrorListener(new MediaPlayer.OnErrorListener() {
				@Override
				public boolean onError(MediaPlayer failed, int what, int extra) {
					ended(failed, FAILED);
					return true;
				}
			});
			next.prepare();
			next.start();
		} catch (IOException | RuntimeException error) {
			next.release();
			stop();
			return false;
		}
		player = next;
		if (!noisyRegistered) {
			noisyRegistered = true;
			context.registerReceiver(noisy, new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY));
		}
		refresh();
		return true;
	}

	// Lets V pick what follows; when it loads nothing and does not restart
	// the track, playback ends.
	private static void ended(MediaPlayer done, int kind) {
		int position;
		synchronized (AudioPlayer.class) {
			if (player != done) return;
			position = done.getCurrentPosition();
		}
		nativeEvent(kind, position);
		synchronized (AudioPlayer.class) {
			if (player == done && (kind == FAILED || !done.isPlaying())) stop();
		}
	}

	private static void pause() {
		player.pause();
		abandonFocus();
		refresh();
	}

	private static boolean resume() {
		if (!focus()) return false;
		player.start();
		refresh();
		return true;
	}

	private static void stop() {
		boolean had = player != null;
		if (had) {
			player.release();
			player = null;
			abandonFocus();
		}
		if (noisyRegistered) {
			noisyRegistered = false;
			try {
				context.unregisterReceiver(noisy);
			} catch (IllegalArgumentException ignored) {
				// Already gone.
			}
		}
		refresh();
	}

	private static void pauseFromSystem() {
		int position;
		synchronized (AudioPlayer.class) {
			if (player == null || !player.isPlaying()) return;
			pause();
			position = player.getCurrentPosition();
		}
		nativeEvent(PAUSED, position);
	}

	// From the notification, lock screen and headset, on the main thread.
	static void control(String action) {
		int kind;
		int position;
		synchronized (AudioPlayer.class) {
			if (player == null) return;
			switch (action) {
				case ACTION_TOGGLE:
					if (player.isPlaying()) {
						pause();
						kind = PAUSED;
					} else {
						if (!resume()) return;
						kind = RESUMED;
					}
					break;
				case ACTION_NEXT: kind = NEXT; break;
				case ACTION_PREVIOUS: kind = PREVIOUS; break;
				case ACTION_STOP: kind = STOPPED; stop(); break;
				default: return;
			}
			position = player != null ? player.getCurrentPosition() : 0;
		}
		nativeEvent(kind, position);
	}

	private static void controlPlay(boolean play) {
		synchronized (AudioPlayer.class) {
			if (player == null || player.isPlaying() == play) return;
		}
		control(ACTION_TOGGLE);
	}

	private static void controlSeek(long position) {
		synchronized (AudioPlayer.class) {
			if (player == null) return;
			player.seekTo((int) position);
			refresh();
		}
		nativeEvent(SEEKED, (int) position);
	}

	static Notification currentNotification() {
		return notification;
	}

	// The session and notification are rebuilt on the main thread, coalesced.
	private static void refresh() {
		main.removeCallbacks(publisher);
		main.post(publisher);
	}

	private static final Runnable publisher = new Runnable() {
		@Override
		public void run() {
			publish();
		}
	};

	private static synchronized void publish() {
		NotificationManager manager = context.getSystemService(NotificationManager.class);
		if (player == null) {
			if (session != null) {
				session.setActive(false);
				session.release();
				session = null;
			}
			notification = null;
			if (serviceStarted) {
				serviceStarted = false;
				context.stopService(new Intent(context, AudioService.class));
			}
			manager.cancel(NOTIFICATION_ID);
			return;
		}
		if (session == null) {
			session = new MediaSession(context, "ui2 audio");
			session.setCallback(new MediaSession.Callback() {
				@Override public void onPlay() { controlPlay(true); }
				@Override public void onPause() { controlPlay(false); }
				@Override public void onSkipToNext() { control(ACTION_NEXT); }
				@Override public void onSkipToPrevious() { control(ACTION_PREVIOUS); }
				@Override public void onStop() { control(ACTION_STOP); }
				@Override public void onSeekTo(long position) { controlSeek(position); }
			});
			PendingIntent open = openIntent();
			if (open != null) session.setSessionActivity(open);
		}
		MediaMetadata.Builder metadata = new MediaMetadata.Builder()
			.putString(MediaMetadata.METADATA_KEY_TITLE, title)
			.putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
			.putLong(MediaMetadata.METADATA_KEY_DURATION, player.getDuration());
		if (artwork != null) metadata.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork);
		session.setMetadata(metadata.build());
		boolean playing = player.isPlaying();
		long actions = PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_PLAY_PAUSE
			| PlaybackState.ACTION_STOP | PlaybackState.ACTION_SEEK_TO;
		if (hasNext) actions |= PlaybackState.ACTION_SKIP_TO_NEXT;
		if (hasPrevious) actions |= PlaybackState.ACTION_SKIP_TO_PREVIOUS;
		session.setPlaybackState(new PlaybackState.Builder().setActions(actions)
			.setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED,
				player.getCurrentPosition(), playing ? 1f : 0f)
			.build());
		session.setActive(true);
		ensureChannel(manager);

		Notification.Builder builder = Build.VERSION.SDK_INT >= 26
			? new Notification.Builder(context, CHANNEL) : new Notification.Builder(context);
		builder.setSmallIcon(smallIcon())
			.setContentTitle(title)
			.setContentText(artist)
			.setLargeIcon(artwork)
			.setDeleteIntent(controlIntent(ACTION_STOP))
			.setVisibility(Notification.VISIBILITY_PUBLIC)
			.setShowWhen(false)
			.setOngoing(playing);
		PendingIntent open = openIntent();
		if (open != null) builder.setContentIntent(open);
		// Previous, play or pause and next show in the compact view; close is
		// always the last action.
		int count = 0;
		if (hasPrevious) {
			builder.addAction(action(android.R.drawable.ic_media_previous, labels[4], ACTION_PREVIOUS));
			count++;
		}
		builder.addAction(playing
			? action(android.R.drawable.ic_media_pause, labels[2], ACTION_TOGGLE)
			: action(android.R.drawable.ic_media_play, labels[1], ACTION_TOGGLE));
		count++;
		if (hasNext) {
			builder.addAction(action(android.R.drawable.ic_media_next, labels[3], ACTION_NEXT));
			count++;
		}
		builder.addAction(action(android.R.drawable.ic_menu_close_clear_cancel, labels[5], ACTION_STOP));
		int[] shown = new int[count];
		for (int i = 0; i < count; i++) shown[i] = i;
		builder.setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken())
			.setShowActionsInCompactView(shown));
		notification = builder.build();
		if (!serviceStarted) {
			serviceStarted = true;
			try {
				context.startService(new Intent(context, AudioService.class));
			} catch (RuntimeException exception) {
				serviceStarted = false;
			}
		}
		manager.notify(NOTIFICATION_ID, notification);
	}

	private static void ensureChannel(NotificationManager manager) {
		if (channelReady || Build.VERSION.SDK_INT < 26) return;
		channelReady = true;
		NotificationChannel channel = new NotificationChannel(CHANNEL, labels[0], NotificationManager.IMPORTANCE_LOW);
		channel.setShowBadge(false);
		manager.createNotificationChannel(channel);
	}

	// The application's monochrome ic_notification drawable, or the system's
	// play icon.
	private static int smallIcon() {
		int icon = context.getResources().getIdentifier("ic_notification", "drawable", context.getPackageName());
		return icon != 0 ? icon : android.R.drawable.ic_media_play;
	}

	private static PendingIntent openIntent() {
		Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
		if (launch == null) return null;
		launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
		return PendingIntent.getActivity(context, NOTIFICATION_ID, launch,
			PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
	}

	private static Notification.Action action(int icon, String label, String control) {
		return new Notification.Action.Builder(Icon.createWithResource(context, icon), label,
			controlIntent(control)).build();
	}

	private static PendingIntent controlIntent(String control) {
		Intent intent = new Intent(context, AudioService.class).setAction(control);
		return PendingIntent.getService(context, control.hashCode(), intent,
			PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
	}
}
