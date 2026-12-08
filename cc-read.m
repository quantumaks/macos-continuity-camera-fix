#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>

int main(void) {
    @autoreleasepool {
        void *handle = dlopen(
            "/System/Library/PrivateFrameworks/"
            "AVFCapture.framework/Versions/A/AVFCapture",
            RTLD_LAZY
        );

        if (!handle) {
            puts(dlerror());
            return 1;
        }

        Class cls = NSClassFromString(
            @"AVCaptureProprietaryDefaultsSingleton"
        );

        if (!cls) {
            puts("Class not found");
            return 1;
        }

        NSString *key =
            @"global/continuitycapture/enabled-on-mac";

        id (*getObject)(id, SEL, id) =
            (id (*)(id, SEL, id))objc_msgSend;

        id (*getDomain)(id, SEL) =
            (id (*)(id, SEL))objc_msgSend;

        id domain = getDomain(
            cls,
            sel_registerName("proprietaryDefaultsDomainForClient")
        );

        id value = getObject(
            cls,
            sel_registerName("objectForKey:"),
            key
        );

        NSLog(@"Domain: %@", domain);
        NSLog(@"Key: %@", key);
        NSLog(@"Value: %@", value);
        NSLog(@"Type: %@", [value class]);
    }

    return 0;
}
