package io.v.ui2;

import android.app.Notification;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

// Keeps AudioPlayer's media notification in the foreground while a track is
// loaded, so playback carries on in the background, and routes the
// notification's buttons back to the player.
public final class AudioService extends Service {
	@Override
	public int onStartCommand(Intent intent, int flags, int startId) {
		Notification notification = AudioPlayer.currentNotification();
		if (notification == null) {
			stopSelf();
			return START_NOT_STICKY;
		}
		if (Build.VERSION.SDK_INT >= 29) {
			startForeground(AudioPlayer.NOTIFICATION_ID, notification,
				ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
		} else {
			startForeground(AudioPlayer.NOTIFICATION_ID, notification);
		}
		String action = intent != null ? intent.getAction() : null;
		if (action != null) AudioPlayer.control(action);
		return START_NOT_STICKY;
	}

	@Override
	public void onTaskRemoved(Intent rootIntent) {
		AudioPlayer.control(AudioPlayer.ACTION_STOP);
		stopSelf();
	}

	@Override
	public IBinder onBind(Intent intent) {
		return null;
	}
}
