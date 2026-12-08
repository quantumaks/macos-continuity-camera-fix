#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>

int main(void) {
    @autoreleasepool {
        if (!dlopen(
            "/System/Library/PrivateFrameworks/"
            "AVFCapture.framework/Versions/A/AVFCapture",
            RTLD_LAZY
        )) {
            puts(dlerror());
            return 1;
        }

        Class cls = NSClassFromString(
            @"AVCaptureProprietaryDefaultsSingleton"
        );

        SEL getter = sel_registerName("objectForKey:");
        SEL setter = sel_registerName("setObject:forKey:");

        if (!cls ||
            ![cls respondsToSelector:getter] ||
            ![cls respondsToSelector:setter]) {
            puts("API unavailable");
            return 1;
        }

        NSString *key =
            @"global/continuitycapture/enabled-on-mac";

        id (*get)(id, SEL, id) =
            (id (*)(id, SEL, id))objc_msgSend;

        void (*set)(id, SEL, id, id) =
            (void (*)(id, SEL, id, id))objc_msgSend;

        NSLog(@"Before: %@", get(cls, getter, key));

        set(cls, setter, @YES, key);

        NSLog(@"After: %@", get(cls, getter, key));
    }

    return 0;
}
