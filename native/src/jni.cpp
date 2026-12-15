#include <jni.h>
#include <cstring>
#include "classplus_ai.h"
extern "C" JNIEXPORT void JNICALL Java_app_classplus_nativeapp_NativeAI_reset(JNIEnv*, jobject) { cp_reset(); }
extern "C" JNIEXPORT void JNICALL Java_app_classplus_nativeapp_NativeAI_cancel(JNIEnv*, jobject) { cp_cancel(); }
extern "C" JNIEXPORT jbyteArray JNICALL Java_app_classplus_nativeapp_NativeAI_generate(JNIEnv *env, jobject, jbyteArray path, jbyteArray prompt, jint threads) {
    auto p = env->GetByteArrayElements(path, nullptr);
    auto q = env->GetByteArrayElements(prompt, nullptr);
    if (!p || !q) { if (p) env->ReleaseByteArrayElements(path,p,JNI_ABORT); if (q) env->ReleaseByteArrayElements(prompt,q,JNI_ABORT); return nullptr; }
    int success = 0;
    char *result = cp_generate(reinterpret_cast<char*>(p), reinterpret_cast<char*>(q), threads, &success);
    env->ReleaseByteArrayElements(path,p,JNI_ABORT); env->ReleaseByteArrayElements(prompt,q,JNI_ABORT);
    if (!result) return nullptr;
    auto n = static_cast<jsize>(std::strlen(result));
    jbyteArray output = env->NewByteArray(n+1);
    if (output) {
        jbyte code = static_cast<jbyte>(success);
        env->SetByteArrayRegion(output,0,1,&code);
        env->SetByteArrayRegion(output,1,n,reinterpret_cast<jbyte*>(result));
    }
    cp_free(result);
    return output;
}
