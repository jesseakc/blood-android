#include <android/native_activity.h>
#include <jni.h>

__attribute__((visibility("default"))) void ANativeActivity_onCreate(
    ANativeActivity *activity, void *saved_state, size_t saved_state_size) {
    (void)activity;
    (void)saved_state;
    (void)saved_state_size;
}

__attribute__((visibility("default"))) jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)vm;
    (void)reserved;
    return JNI_VERSION_1_6;
}
