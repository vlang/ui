// JNI bridge for core/audio_android.c.v: calls the static methods of
// io.v.ui2.AudioPlayer (android/java/io/v/ui2/AudioPlayer.java).
//
// AudioPlayer.init(context) calls nativeInit, which keeps the Java VM and a
// global reference to the class: a thread V attaches cannot find application
// classes with FindClass, whose class loader is the system's. Calls may come
// from any thread; one that is not attached to the JVM is attached for the
// call. Events arrive through nativeEvent on the main thread and go straight
// to ui2_audio_native_event in core/audio.v.
#ifndef UI2_AUDIO_ANDROID_H
#define UI2_AUDIO_ANDROID_H

#include <jni.h>
#include <stdlib.h>
#include <string.h>

extern void ui2_audio_native_event(int kind, int position_ms);

static JavaVM *ui2_audio_vm = NULL;
static jclass ui2_audio_class = NULL;

JNIEXPORT void JNICALL Java_io_v_ui2_AudioPlayer_nativeInit(JNIEnv *env, jclass cls) {
	if (ui2_audio_class != NULL) return;
	(*env)->GetJavaVM(env, &ui2_audio_vm);
	ui2_audio_class = (jclass)(*env)->NewGlobalRef(env, cls);
}

JNIEXPORT void JNICALL Java_io_v_ui2_AudioPlayer_nativeEvent(JNIEnv *env, jclass cls, jint kind,
		jint position) {
	(void)env;
	(void)cls;
	ui2_audio_native_event((int)kind, (int)position);
}

static JNIEnv *ui2_audio_env(int *attached) {
	*attached = 0;
	if (ui2_audio_vm == NULL || ui2_audio_class == NULL) return NULL;
	JNIEnv *env = NULL;
	if ((*ui2_audio_vm)->GetEnv(ui2_audio_vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
	if ((*ui2_audio_vm)->AttachCurrentThread(ui2_audio_vm, &env, NULL) != JNI_OK) return NULL;
	*attached = 1;
	return env;
}

static void ui2_audio_release(JNIEnv *env, int attached) {
	if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
	if (attached) (*ui2_audio_vm)->DetachCurrentThread(ui2_audio_vm);
}

static jstring ui2_audio_string(JNIEnv *env, const char *utf8) {
	return (*env)->NewStringUTF(env, utf8 != NULL ? utf8 : "");
}

static int ui2_audio_android_command(const char *action, const char *path, int value) {
	int attached = 0;
	JNIEnv *env = ui2_audio_env(&attached);
	if (env == NULL) return 0;
	int result = 0;
	jmethodID method = (*env)->GetStaticMethodID(env, ui2_audio_class, "command",
		"(Ljava/lang/String;Ljava/lang/String;I)I");
	if (method != NULL) {
		jstring jaction = ui2_audio_string(env, action);
		jstring jpath = ui2_audio_string(env, path);
		result = (*env)->CallStaticIntMethod(env, ui2_audio_class, method, jaction, jpath, (jint)value);
		(*env)->DeleteLocalRef(env, jaction);
		(*env)->DeleteLocalRef(env, jpath);
	}
	if ((*env)->ExceptionCheck(env)) result = 0;
	ui2_audio_release(env, attached);
	return result;
}

static void ui2_audio_android_now_playing(const char *title, const char *artist, const char *artwork,
		int has_next, int has_previous) {
	int attached = 0;
	JNIEnv *env = ui2_audio_env(&attached);
	if (env == NULL) return;
	jmethodID method = (*env)->GetStaticMethodID(env, ui2_audio_class, "nowPlaying",
		"(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;ZZ)V");
	if (method != NULL) {
		jstring jtitle = ui2_audio_string(env, title);
		jstring jartist = ui2_audio_string(env, artist);
		jstring jartwork = ui2_audio_string(env, artwork);
		(*env)->CallStaticVoidMethod(env, ui2_audio_class, method, jtitle, jartist, jartwork,
			(jboolean)(has_next != 0), (jboolean)(has_previous != 0));
		(*env)->DeleteLocalRef(env, jtitle);
		(*env)->DeleteLocalRef(env, jartist);
		(*env)->DeleteLocalRef(env, jartwork);
	}
	ui2_audio_release(env, attached);
}

static void ui2_audio_android_labels(const char *labels) {
	int attached = 0;
	JNIEnv *env = ui2_audio_env(&attached);
	if (env == NULL) return;
	jmethodID method = (*env)->GetStaticMethodID(env, ui2_audio_class, "labels", "(Ljava/lang/String;)V");
	if (method != NULL) {
		jstring jlabels = ui2_audio_string(env, labels);
		(*env)->CallStaticVoidMethod(env, ui2_audio_class, method, jlabels);
		(*env)->DeleteLocalRef(env, jlabels);
	}
	ui2_audio_release(env, attached);
}

// Returns a malloc'd line, or NULL when the file is not playable audio.
static char *ui2_audio_android_metadata(const char *path, const char *artwork, int size) {
	int attached = 0;
	JNIEnv *env = ui2_audio_env(&attached);
	if (env == NULL) return NULL;
	char *result = NULL;
	jmethodID method = (*env)->GetStaticMethodID(env, ui2_audio_class, "metadata",
		"(Ljava/lang/String;Ljava/lang/String;I)Ljava/lang/String;");
	if (method != NULL) {
		jstring jpath = ui2_audio_string(env, path);
		jstring jartwork = ui2_audio_string(env, artwork);
		jstring line = (jstring)(*env)->CallStaticObjectMethod(env, ui2_audio_class, method, jpath, jartwork,
			(jint)size);
		if (line != NULL && !(*env)->ExceptionCheck(env)) {
			const char *chars = (*env)->GetStringUTFChars(env, line, NULL);
			if (chars != NULL) {
				result = strdup(chars);
				(*env)->ReleaseStringUTFChars(env, line, chars);
			}
		}
		if (line != NULL) (*env)->DeleteLocalRef(env, line);
		(*env)->DeleteLocalRef(env, jpath);
		(*env)->DeleteLocalRef(env, jartwork);
	}
	ui2_audio_release(env, attached);
	return result;
}

#endif
