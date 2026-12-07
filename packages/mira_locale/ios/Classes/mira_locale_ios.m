// Piccoli aiuti iOS per Mira sul telefono, chiamati da Dart con dart:ffi.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#define ML_EXPORT __attribute__((visibility("default"))) __attribute__((used))

// I file del modello (decine di GB) non devono finire nel backup iCloud.
ML_EXPORT int ml_escludi_backup(const char * percorso) {
    @autoreleasepool {
        NSURL * url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:percorso]];
        NSError * e = nil;
        BOOL ok = [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&e];
        return ok ? 0 : -1;
    }
}

// Tiene lo schermo acceso durante lo scaricamento (iOS sospende l'app a schermo spento).
ML_EXPORT void ml_schermo_acceso(int acceso) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication sharedApplication].idleTimerDisabled = acceso ? YES : NO;
    });
}

// Spazio libero sul disco, in MB (quello che conta per le app, come in Impostazioni).
ML_EXPORT double ml_spazio_libero_mb(void) {
    @autoreleasepool {
        NSURL * home = [NSURL fileURLWithPath:NSHomeDirectory()];
        NSError * e = nil;
        NSDictionary * v = [home resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey] error:&e];
        NSNumber * n = v[NSURLVolumeAvailableCapacityForImportantUsageKey];
        return n ? n.doubleValue / 1048576.0 : -1;
    }
}
