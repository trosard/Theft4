#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, Theft4TouchModeOverride) {
    Theft4TouchModeOverrideAuto = 0,
    Theft4TouchModeOverrideOnFoot = 1,
    Theft4TouchModeOverrideDriving = 2,
};

typedef NS_ENUM(NSInteger, Theft4SteeringStyle) {
    Theft4SteeringStyleWheel = 0,
    Theft4SteeringStyleButtons = 1,
    Theft4SteeringStyleStick = 2,
    Theft4SteeringStyleTilt = 3,
};

// Native UIKit + CoreMotion touch HUD for GTA IV (on-foot, driving, phone,
// and live layout customization) with zero emulator or JIT dependencies.
@interface Theft4TouchControls : UIView
@property(nonatomic, getter=isActive) BOOL active;
@property(nonatomic) Theft4TouchModeOverride modeOverride;
@property(nonatomic) Theft4SteeringStyle steeringStyle;
@property(nonatomic) BOOL hapticsEnabled;
@property(nonatomic) BOOL gyroAimEnabled;
@property(nonatomic) BOOL dynamicLeftStick;
@property(nonatomic) CGFloat controlScale;   // 0.75 .. 1.35, default 1.0
@property(nonatomic) CGFloat controlOpacity; // 0.35 .. 1.00, default 0.82
@property(nonatomic, getter=isEditingLayout) BOOL editingLayout;
@property(nonatomic, getter=isPhoneDrawerOpen) BOOL phoneDrawerOpen;
@property(nonatomic, copy) void (^onFinishEditing)(void);
@property(nonatomic, copy) void (^onPauseMenuRequested)(void);

// Preview helpers used by Theft4LauncherPreview without a running guest.
@property(nonatomic) CGFloat previewThrottleRatio;
@property(nonatomic) CGFloat previewWheelAngle;

- (void)reloadPreferencesFromDefaults;
- (void)resetLayoutToDefaults;
- (void)releaseAllTouches;
@end
