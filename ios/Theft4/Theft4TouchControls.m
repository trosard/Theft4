// Context-aware GTA IV touch HUD for iOS/iPadOS.
// Xbox 360 bitmasks and input merge contract connect through theft4_touch_input.h.
#import "Theft4TouchControls.h"
#import <CoreMotion/CoreMotion.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include "theft4_touch_input.h"

static UIColor *T4Ink(unsigned rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                           green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0
                           alpha:alpha];
}

typedef NS_ENUM(NSInteger, T4Group) {
    T4GroupUtility = 0,
    T4GroupOnFoot = 1,
    T4GroupDriving = 2,
    T4GroupPhone = 3,
    T4GroupMenu = 4,
};

typedef NS_ENUM(NSInteger, T4Kind) {
    T4KindButton = 0,
    T4KindMoveStick = 1,
    T4KindSteeringWheel = 2,
    T4KindPedalGas = 3,
    T4KindPedalBrake = 4,
    T4KindDualPrevNext = 5,
    T4KindTiltBar = 6,
    T4KindSteerLeft = 7,
    T4KindSteerRight = 8,
    T4KindUtilityTogglePhone = 9,
    T4KindUtilityCycleMode = 10,
    T4KindUtilityEdit = 11,
    T4KindUtilityPauseMenu = 12,
};

typedef struct {
    const char *cid;
    const char *caption;
    const char *symbol;
    T4Group group;
    T4Kind kind;
    CGFloat x, y, w, h; // Normalized within safe-area (or parent container for phone drawer)
    uint16_t button;
    uint16_t secondaryButton;
    int trigger; // 0=none, 1=LT, 2=RT
    BOOL circular;
    BOOL forwardLookSwipe;
    BOOL accentBorder;
} T4Spec;

static const T4Spec kSpecs[] = {
    // Top quiet utility bar (safe-area top center)
    {"util.menu",   "Menü",    "pause.fill",          T4GroupUtility, T4KindUtilityPauseMenu,  0.340, 0.016, 40, 32, 0,      0,      0, NO,  NO,  NO},
    {"util.map",    "Harita",  "map",                 T4GroupUtility, T4KindButton,           0.392, 0.016, 40, 32, 0x0010, 0,      0, NO,  NO,  NO},
    {"util.cam",    "Kamera",  "video",               T4GroupUtility, T4KindButton,           0.444, 0.016, 40, 32, 0x0020, 0,      0, NO,  NO,  NO},
    {"util.phone",  "Tel",     "phone",               T4GroupUtility, T4KindUtilityTogglePhone,0.496, 0.016, 40, 32, 0,      0,      0, NO,  NO,  NO},
    {"util.mode",   "Oto",     "car",                 T4GroupUtility, T4KindUtilityCycleMode, 0.548, 0.016, 68, 32, 0,      0,      0, NO,  NO,  NO},
    {"util.edit",   "Düzen",   "slider.horizontal.3", T4GroupUtility, T4KindUtilityEdit,      0.628, 0.016, 40, 32, 0,      0,      0, NO,  NO,  NO},

    // On-Foot tactical controls
    {"foot.stick",  "Hareket", NULL,                  T4GroupOnFoot,  T4KindMoveStick,        0.040, 0.520, 144, 144, 0,     0,      0, YES, NO,  NO},
    {"foot.crouch", "Eğil",    "figure.stand",        T4GroupOnFoot,  T4KindButton,           0.050, 0.360, 48, 48,  0x0040, 0,      0, YES, NO,  NO},
    {"foot.lookbk", "Arka",    "eye.fill",            T4GroupOnFoot,  T4KindButton,           0.125, 0.360, 48, 48,  0x0080, 0,      0, YES, NO,  NO},
    {"foot.weap",   "Silah",   "chevron.left",        T4GroupOnFoot,  T4KindDualPrevNext,     0.745, 0.220, 108, 36, 0x0004, 0x0008, 0, NO,  NO,  NO},
    {"foot.fire",   "Ateş",    "scope",               T4GroupOnFoot,  T4KindButton,           0.815, 0.480, 72, 72,  0,      0,      2, YES, YES, YES},
    {"foot.aim",    "Nişan",   "viewfinder",          T4GroupOnFoot,  T4KindButton,           0.715, 0.460, 56, 56,  0,      0,      1, YES, YES, NO},
    {"foot.sprint", "Koş",     "figure.walk",         T4GroupOnFoot,  T4KindButton,           0.790, 0.720, 56, 56,  0x1000, 0,      0, YES, NO,  NO},
    {"foot.jump",   "Zıpla",   "arrow.up",            T4GroupOnFoot,  T4KindButton,           0.700, 0.650, 52, 52,  0x4000, 0,      0, YES, NO,  NO},
    {"foot.cover",  "Siper",   "shield.fill",         T4GroupOnFoot,  T4KindButton,           0.895, 0.310, 52, 52,  0x0200, 0,      0, YES, NO,  NO},
    {"foot.reload", "Şarjör",  "arrow.clockwise",     T4GroupOnFoot,  T4KindButton,           0.895, 0.680, 48, 48,  0x2000, 0,      0, YES, NO,  NO},
    {"foot.enter",  "Araca",   "car.fill",            T4GroupOnFoot,  T4KindButton,           0.680, 0.310, 52, 52,  0x8000, 0,      0, YES, NO,  NO},
    {"foot.action", "Eylem",   "hand.raised.fill",    T4GroupOnFoot,  T4KindButton,           0.595, 0.730, 48, 48,  0x0100, 0,      0, YES, NO,  NO},

    // Vehicle cockpit controls
    {"drv.wheel",   "Direk.",  NULL,                  T4GroupDriving, T4KindSteeringWheel,    0.035, 0.480, 156, 156, 0x0040, 0,     0, YES, NO,  NO},
    {"drv.stick",   "Yön",     NULL,                  T4GroupDriving, T4KindMoveStick,        0.045, 0.510, 140, 140, 0,      0,     0, YES, NO,  NO},
    {"drv.left",    "Sol",     "chevron.left",        T4GroupDriving, T4KindSteerLeft,        0.035, 0.590, 72, 72,  0,      0,     0, NO,  NO,  NO},
    {"drv.right",   "Sağ",     "chevron.right",       T4GroupDriving, T4KindSteerRight,       0.145, 0.590, 72, 72,  0,      0,     0, NO,  NO,  NO},
    {"drv.tilt",    "Eğim",    NULL,                  T4GroupDriving, T4KindTiltBar,          0.040, 0.660, 148, 44,  0,      0,     0, NO,  NO,  NO},
    {"drv.horn",    "Korna",   "speaker.wave.2.fill", T4GroupDriving, T4KindButton,           0.215, 0.710, 48, 48,  0x0040, 0,     0, YES, NO,  NO},
    {"drv.radio",   "Radyo",   "chevron.left",        T4GroupDriving, T4KindDualPrevNext,     0.035, 0.340, 108, 36, 0x0004, 0x0008, 0, NO,  NO,  NO},
    {"drv.lights",  "Far",     "bolt.fill",           T4GroupDriving, T4KindButton,           0.190, 0.340, 44, 44,  0x4000, 0,     0, YES, NO,  NO},
    {"drv.gas",     "Gaz",     "arrow.up",            T4GroupDriving, T4KindPedalGas,         0.865, 0.480, 60, 128, 0,      0,     2, NO,  NO,  YES},
    {"drv.brake",   "Fren",    "arrow.down",          T4GroupDriving, T4KindPedalBrake,       0.765, 0.540, 56, 104, 0,      0,     1, NO,  NO,  NO},
    {"drv.hbrake",  "El Fr.",  "exclamationmark.octagon.fill", T4GroupDriving, T4KindButton,  0.675, 0.680, 56, 56,  0x0200, 0,     0, YES, NO,  NO},
    {"drv.exit",    "İn",      "car.fill",            T4GroupDriving, T4KindButton,           0.765, 0.330, 52, 52,  0x8000, 0,     0, YES, NO,  NO},
    {"drv.fire",    "Ateş",    "scope",               T4GroupDriving, T4KindButton,           0.865, 0.300, 56, 56,  0x0100, 0,     0, YES, YES, NO},
    {"drv.cine",    "Sinema",  "film",                T4GroupDriving, T4KindButton,           0.675, 0.460, 48, 48,  0x2000, 0,     0, YES, NO,  NO},
    {"drv.lookbk",  "Arka",    "arrow.uturn.backward",T4GroupDriving, T4KindButton,           0.590, 0.720, 48, 48,  0x0080, 0,     0, YES, NO,  NO},

    // Menu prompt shortcut strip (shown when pause/frontend screen is active)
    {"menu.up",     "Yukarı",  "chevron.up",          T4GroupMenu,    T4KindButton,           0.070, 0.500, 48, 48,  0x0001, 0,     0, NO,  NO,  NO},
    {"menu.down",   "Aşağı",   "chevron.down",        T4GroupMenu,    T4KindButton,           0.070, 0.720, 48, 48,  0x0002, 0,     0, NO,  NO,  NO},
    {"menu.left",   "Sol",     "chevron.left",        T4GroupMenu,    T4KindButton,           0.020, 0.610, 48, 48,  0x0004, 0,     0, NO,  NO,  NO},
    {"menu.right",  "Sağ",     "chevron.right",       T4GroupMenu,    T4KindButton,           0.120, 0.610, 48, 48,  0x0008, 0,     0, NO,  NO,  NO},
    {"menu.accept", "Seç",     "checkmark",           T4GroupMenu,    T4KindButton,           0.830, 0.680, 60, 60,  0x1000, 0,     0, YES, NO,  YES},
    {"menu.back",   "Geri",    "arrow.uturn.backward",T4GroupMenu,    T4KindButton,           0.730, 0.700, 52, 52,  0x2000, 0,     0, YES, NO,  NO},
    {"menu.waypt",  "İşaret",  "mappin.and.ellipse",  T4GroupMenu,    T4KindButton,           0.830, 0.480, 52, 52,  0x4000, 0,     0, YES, NO,  NO},
};

static const NSInteger kSpecCount = sizeof(kSpecs) / sizeof(kSpecs[0]);

// Keys for NSUserDefaults persistence
static NSString *const kPrefModeOverride = @"Theft4TouchModeOverride";
static NSString *const kPrefSteeringStyle = @"Theft4TouchSteeringStyle";
static NSString *const kPrefHaptics = @"Theft4TouchHaptics";
static NSString *const kPrefGyroAim = @"Theft4TouchGyroAim";
static NSString *const kPrefDynamicStick = @"Theft4TouchDynamicStick";
static NSString *const kPrefScale = @"Theft4TouchScale";
static NSString *const kPrefOpacity = @"Theft4TouchOpacity";
static NSString *const kPrefCustomLayout = @"Theft4TouchCustomLayoutV2";

@interface T4ControlView : UIView
@property(nonatomic) NSInteger specIndex;
@property(nonatomic, readonly) UIImageView *iconView;
@property(nonatomic, readonly) UILabel *captionLabel;
@property(nonatomic, readonly) UIView *fillBar;
@property(nonatomic, readonly) UIView *knobView;
@property(nonatomic, readonly) UIView *ringView;
@property(nonatomic, readonly) CAShapeLayer *wheelLayer;
@property(nonatomic, readonly) UIView *hubView;
@property(nonatomic, readonly) UILabel *leftHalfLabel;
@property(nonatomic, readonly) UILabel *rightHalfLabel;
@property(nonatomic) BOOL pressedVisual;
@property(nonatomic) BOOL latchedVisual;
@property(nonatomic) CGFloat fillRatio;
@property(nonatomic) CGFloat wheelRadians;
@end

@implementation T4ControlView
- (instancetype)initWithSpec:(const T4Spec *)spec index:(NSInteger)idx {
    if ((self = [super initWithFrame:CGRectZero])) {
        _specIndex = idx;
        self.userInteractionEnabled = NO;
        self.backgroundColor = T4Ink(0x111B1D, 0.56);
        self.layer.borderWidth = spec->accentBorder ? 1.25 : 1.0;
        self.layer.borderColor = (spec->accentBorder ? T4Ink(0xE6B56B, 0.45) : T4Ink(0xE5DECA, 0.22)).CGColor;
        self.clipsToBounds = YES;

        if (spec->kind == T4KindMoveStick) {
            self.backgroundColor = T4Ink(0x111B1D, 0.34);
            _ringView = [UIView new];
            _ringView.userInteractionEnabled = NO;
            _ringView.layer.borderWidth = 1.5;
            _ringView.layer.borderColor = T4Ink(0xE5DECA, 0.20).CGColor;
            [self addSubview:_ringView];

            _knobView = [UIView new];
            _knobView.userInteractionEnabled = NO;
            _knobView.backgroundColor = T4Ink(0x243236, 0.85);
            _knobView.layer.borderWidth = 1.5;
            _knobView.layer.borderColor = T4Ink(0xE5DECA, 0.55).CGColor;
            [self addSubview:_knobView];
        } else if (spec->kind == T4KindSteeringWheel) {
            self.backgroundColor = UIColor.clearColor;
            self.layer.borderWidth = 0;
            self.clipsToBounds = NO;

            _wheelLayer = [CAShapeLayer layer];
            _wheelLayer.fillColor = UIColor.clearColor.CGColor;
            _wheelLayer.strokeColor = T4Ink(0xE5DECA, 0.82).CGColor;
            _wheelLayer.lineCap = kCALineCapRound;
            _wheelLayer.lineJoin = kCALineJoinRound;
            [self.layer addSublayer:_wheelLayer];

            _hubView = [UIView new];
            _hubView.userInteractionEnabled = NO;
            _hubView.backgroundColor = T4Ink(0x111B1D, 0.80);
            _hubView.layer.borderWidth = 1.25;
            _hubView.layer.borderColor = T4Ink(0xE6B56B, 0.65).CGColor;
            [self addSubview:_hubView];

            _iconView = [UIImageView new];
            _iconView.contentMode = UIViewContentModeScaleAspectFit;
            _iconView.tintColor = T4Ink(0xE5DECA, 0.90);
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
            _iconView.image = [UIImage systemImageNamed:@"speaker.wave.2.fill" withConfiguration:cfg];
            [_hubView addSubview:_iconView];
        } else if (spec->kind == T4KindPedalGas || spec->kind == T4KindPedalBrake) {
            _fillBar = [UIView new];
            _fillBar.userInteractionEnabled = NO;
            _fillBar.backgroundColor = (spec->kind == T4KindPedalGas)
                ? T4Ink(0xE6B56B, 0.45)
                : T4Ink(0xC96452, 0.45);
            [self addSubview:_fillBar];

            _iconView = [UIImageView new];
            _iconView.contentMode = UIViewContentModeScaleAspectFit;
            _iconView.tintColor = T4Ink(0xE5DECA, 0.92);
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
            _iconView.image = [UIImage systemImageNamed:[NSString stringWithUTF8String:spec->symbol] withConfiguration:cfg];
            [self addSubview:_iconView];

            _captionLabel = [UILabel new];
            _captionLabel.text = [NSString stringWithUTF8String:spec->caption];
            _captionLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
            _captionLabel.textColor = T4Ink(0xE5DECA, 0.88);
            _captionLabel.textAlignment = NSTextAlignmentCenter;
            [self addSubview:_captionLabel];
        } else if (spec->kind == T4KindDualPrevNext) {
            _leftHalfLabel = [UILabel new];
            _leftHalfLabel.text = @"‹";
            _leftHalfLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
            _leftHalfLabel.textColor = T4Ink(0xE5DECA, 0.88);
            _leftHalfLabel.textAlignment = NSTextAlignmentCenter;
            [self addSubview:_leftHalfLabel];

            _captionLabel = [UILabel new];
            _captionLabel.text = [NSString stringWithUTF8String:spec->caption];
            _captionLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
            _captionLabel.textColor = T4Ink(0xABB7B5, 0.92);
            _captionLabel.textAlignment = NSTextAlignmentCenter;
            [self addSubview:_captionLabel];

            _rightHalfLabel = [UILabel new];
            _rightHalfLabel.text = @"›";
            _rightHalfLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
            _rightHalfLabel.textColor = T4Ink(0xE5DECA, 0.88);
            _rightHalfLabel.textAlignment = NSTextAlignmentCenter;
            [self addSubview:_rightHalfLabel];
        } else if (spec->kind == T4KindTiltBar) {
            _fillBar = [UIView new];
            _fillBar.userInteractionEnabled = NO;
            _fillBar.backgroundColor = T4Ink(0xE6B56B, 0.75);
            [self addSubview:_fillBar];

            _captionLabel = [UILabel new];
            _captionLabel.text = @"Eğim Direksiyonu";
            _captionLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
            _captionLabel.textColor = T4Ink(0xE5DECA, 0.88);
            _captionLabel.textAlignment = NSTextAlignmentCenter;
            [self addSubview:_captionLabel];
        } else {
            if (spec->symbol) {
                _iconView = [UIImageView new];
                _iconView.contentMode = UIViewContentModeScaleAspectFit;
                _iconView.tintColor = T4Ink(0xE5DECA, 0.94);
                CGFloat pt = (spec->group == T4GroupUtility) ? 14 : 18;
                UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightMedium];
                _iconView.image = [UIImage systemImageNamed:[NSString stringWithUTF8String:spec->symbol] withConfiguration:cfg];
                [self addSubview:_iconView];
            }
            if (spec->caption && spec->group != T4GroupUtility) {
                _captionLabel = [UILabel new];
                _captionLabel.text = [NSString stringWithUTF8String:spec->caption];
                _captionLabel.font = [UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
                _captionLabel.textColor = T4Ink(0xABB7B5, 0.92);
                _captionLabel.textAlignment = NSTextAlignmentCenter;
                _captionLabel.adjustsFontSizeToFitWidth = YES;
                _captionLabel.minimumScaleFactor = 0.75;
                [self addSubview:_captionLabel];
            } else if (spec->kind == T4KindUtilityCycleMode) {
                _captionLabel = [UILabel new];
                _captionLabel.text = @"Oto";
                _captionLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
                _captionLabel.textColor = T4Ink(0xE5DECA, 0.92);
                _captionLabel.textAlignment = NSTextAlignmentCenter;
                [self addSubview:_captionLabel];
            }
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const T4Spec *spec = &kSpecs[_specIndex];
    CGRect b = self.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;

    if (spec->kind == T4KindMoveStick) {
        self.layer.cornerRadius = b.size.width * 0.5;
        _ringView.frame = CGRectInset(b, 8, 8);
        _ringView.layer.cornerRadius = _ringView.bounds.size.width * 0.5;
        CGFloat knobD = b.size.width * 0.38;
        if (CGRectIsEmpty(_knobView.bounds)) {
            _knobView.bounds = CGRectMake(0, 0, knobD, knobD);
            _knobView.center = CGPointMake(b.size.width * 0.5, b.size.height * 0.5);
        } else {
            _knobView.bounds = CGRectMake(0, 0, knobD, knobD);
        }
        _knobView.layer.cornerRadius = knobD * 0.5;
    } else if (spec->kind == T4KindSteeringWheel) {
        CGFloat r = MIN(b.size.width, b.size.height) * 0.44;
        CGPoint c = CGPointMake(b.size.width * 0.5, b.size.height * 0.5);
        _wheelLayer.frame = b;
        _wheelLayer.lineWidth = 10.0;
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p addArcWithCenter:c radius:r startAngle:0 endAngle:M_PI * 2 clockwise:YES];
        // Three steering spokes (left, right, bottom)
        [p moveToPoint:CGPointMake(c.x - r * 0.92, c.y)];
        [p addLineToPoint:CGPointMake(c.x + r * 0.92, c.y)];
        [p moveToPoint:c];
        [p addLineToPoint:CGPointMake(c.x, c.y + r * 0.92)];
        // Top-center index notch
        [p moveToPoint:CGPointMake(c.x, c.y - r - 5)];
        [p addLineToPoint:CGPointMake(c.x, c.y - r + 7)];
        _wheelLayer.path = p.CGPath;

        CGFloat hubD = r * 0.56;
        _hubView.frame = CGRectMake(c.x - hubD * 0.5, c.y - hubD * 0.5, hubD, hubD);
        _hubView.layer.cornerRadius = hubD * 0.5;
        _iconView.frame = CGRectInset(_hubView.bounds, 10, 10);
    } else if (spec->kind == T4KindPedalGas || spec->kind == T4KindPedalBrake) {
        self.layer.cornerRadius = 12;
        CGFloat h = b.size.height * MAX(0.0, MIN(1.0, _fillRatio));
        _fillBar.frame = CGRectMake(0, b.size.height - h, b.size.width, h);
        _iconView.frame = CGRectMake((b.size.width - 22) * 0.5, b.size.height * 0.24, 22, 22);
        _captionLabel.frame = CGRectMake(4, b.size.height - 22, b.size.width - 8, 16);
    } else if (spec->kind == T4KindDualPrevNext) {
        self.layer.cornerRadius = 10;
        CGFloat third = b.size.width / 3.0;
        _leftHalfLabel.frame = CGRectMake(0, 0, third, b.size.height);
        _captionLabel.frame = CGRectMake(third, 0, third, b.size.height);
        _rightHalfLabel.frame = CGRectMake(third * 2.0, 0, third, b.size.height);
    } else if (spec->kind == T4KindTiltBar) {
        self.layer.cornerRadius = 10;
        _captionLabel.frame = CGRectMake(6, 2, b.size.width - 12, 16);
        CGFloat barW = 14;
        CGFloat x = (b.size.width - barW) * (0.5 + 0.42 * MAX(-1.0, MIN(1.0, _wheelRadians)));
        _fillBar.frame = CGRectMake(x, b.size.height - 16, barW, 10);
        _fillBar.layer.cornerRadius = 4;
    } else {
        self.layer.cornerRadius = spec->circular ? b.size.width * 0.5 : 10;
        if (spec->kind == T4KindUtilityCycleMode) {
            _iconView.frame = CGRectMake(8, (b.size.height - 16) * 0.5, 16, 16);
            _captionLabel.frame = CGRectMake(26, 0, b.size.width - 30, b.size.height);
        } else if (_iconView && _captionLabel) {
            CGFloat iconSize = MIN(22, b.size.height * 0.40);
            _iconView.frame = CGRectMake((b.size.width - iconSize) * 0.5, b.size.height * 0.20, iconSize, iconSize);
            _captionLabel.frame = CGRectMake(4, b.size.height * 0.62, b.size.width - 8, 13);
        } else if (_iconView) {
            CGFloat pad = (spec->group == T4GroupUtility) ? 7 : 11;
            _iconView.frame = CGRectInset(b, pad, pad);
        }
    }
}

- (void)setFillRatio:(CGFloat)fillRatio {
    _fillRatio = MAX(0.0, MIN(1.0, fillRatio));
    CGRect b = self.bounds;
    if (_fillBar && kSpecs[_specIndex].kind != T4KindTiltBar && b.size.height > 0) {
        CGFloat h = b.size.height * _fillRatio;
        _fillBar.frame = CGRectMake(0, b.size.height - h, b.size.width, h);
    }
}

- (void)setWheelRadians:(CGFloat)wheelRadians {
    _wheelRadians = wheelRadians;
    if (_wheelLayer) {
        _wheelLayer.transform = CATransform3DMakeRotation(wheelRadians, 0, 0, 1);
    } else if (kSpecs[_specIndex].kind == T4KindTiltBar) {
        [self setNeedsLayout];
    }
}

- (void)setPressedVisual:(BOOL)pressed latched:(BOOL)latched editing:(BOOL)editing {
    if (_pressedVisual == pressed && _latchedVisual == latched && !editing) return;
    _pressedVisual = pressed;
    _latchedVisual = latched;
    const T4Spec *spec = &kSpecs[_specIndex];
    if (spec->kind == T4KindSteeringWheel) {
        _wheelLayer.strokeColor = (pressed || latched)
            ? T4Ink(0xE6B56B, 0.95).CGColor
            : T4Ink(0xE5DECA, 0.80).CGColor;
        _hubView.backgroundColor = latched ? T4Ink(0x243236, 0.92) : T4Ink(0x111B1D, 0.80);
        return;
    }
    if (spec->kind == T4KindMoveStick) {
        self.layer.borderColor = (latched ? T4Ink(0xE6B56B, 0.92) : T4Ink(0xE5DECA, 0.24)).CGColor;
        self.layer.borderWidth = latched ? 2.0 : 1.0;
        _knobView.backgroundColor = (pressed || latched) ? T4Ink(0xE6B56B, 0.85) : T4Ink(0x243236, 0.85);
        return;
    }
    BOOL hi = pressed || latched;
    self.backgroundColor = hi ? T4Ink(0x243236, 0.88) : T4Ink(0x111B1D, 0.56);
    self.layer.borderWidth = (hi || editing) ? 1.5 : (spec->accentBorder ? 1.25 : 1.0);
    self.layer.borderColor = editing
        ? T4Ink(0xE6B56B, 0.72).CGColor
        : (hi ? T4Ink(0xE6B56B, 0.94) : (spec->accentBorder ? T4Ink(0xE6B56B, 0.45) : T4Ink(0xE5DECA, 0.22))).CGColor;
    if (_iconView) {
        _iconView.tintColor = hi ? T4Ink(0xE6B56B, 1.0) : T4Ink(0xE5DECA, 0.94);
    }
    [UIView animateWithDuration:0.08 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = pressed ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity;
    } completion:nil];
}
@end

@interface Theft4TouchControls (T4DisplayLink)
- (void)tickDisplayLink:(CADisplayLink *)link;
@end

@interface T4DisplayLinkProxy : NSObject
@property(nonatomic, weak) Theft4TouchControls *target;
- (void)tickDisplayLink:(CADisplayLink *)link;
@end

@implementation T4DisplayLinkProxy
- (void)tickDisplayLink:(CADisplayLink *)link {
    [self.target tickDisplayLink:link];
}
@end

@interface Theft4TouchControls () {
    NSMutableArray<T4ControlView *> *_views;
    NSMapTable<UITouch *, NSMutableDictionary *> *_captures;
    CADisplayLink *_displayLink;

    // Phone Drawer UI
    UIView *_phoneDrawer;
    NSMutableArray<UIButton *> *_phoneButtons;
    uint16_t _phonePulseButtons;
    CFTimeInterval _phonePulseUntil;

    // Layout Editor Bar UI
    UIView *_editorPanel;
    UISegmentedControl *_editorModeSeg;
    UISegmentedControl *_editorSteerSeg;
    UILabel *_editorScaleLabel;
    UILabel *_editorOpacityLabel;
    UIView *_editorGridView;
    NSInteger _editorPreviewMode; // 0 = OnFoot, 1 = Driving
    NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *_customOffsets;

    // Live analog states
    CGPoint _lookDelta;
    int16_t _lookX, _lookY;
    CFTimeInterval _lastTick;
    CFTimeInterval _lastTouchTime;
    BOOL _sprintLatched;
    CGFloat _wheelNorm;        // -1 .. 1
    CGFloat _steerButtonRamp;  // -1 .. 1
    CGFloat _gasRamp;          // 0 .. 1
    CGFloat _brakeRamp;        // 0 .. 1
    CGFloat _pedalTouchGas;    // -1 when unset, else 0..1
    CGFloat _pedalTouchBrake;  // -1 when unset, else 0..1
    BOOL _hadGasTouch;
    BOOL _hadBrakeTouch;

    // Gameplay context state
    theft4_touch_context_mode _liveContext;
    T4Group _activeGameplayGroup;

    // Haptics + Motion
    UIImpactFeedbackGenerator *_lightImpact;
    UIImpactFeedbackGenerator *_heavyImpact;
    UISelectionFeedbackGenerator *_selectionHaptic;
    CFTimeInterval _lastRumblePulse;
    CMMotionManager *_motionManager;

    CGRect _lastBounds;
    UIEdgeInsets _lastInsets;
}
@end

@implementation Theft4TouchControls

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.multipleTouchEnabled = YES;
        self.hidden = YES;
        self.accessibilityIdentifier = @"game.touchControls";
        _controlScale = 1.0;
        _controlOpacity = 0.82;
        _hapticsEnabled = YES;
        _dynamicLeftStick = YES;
        _activeGameplayGroup = T4GroupOnFoot;
        _liveContext = THEFT4_TOUCH_CTX_ON_FOOT;
        _pedalTouchGas = -1;
        _pedalTouchBrake = -1;

        _captures = [NSMapTable strongToStrongObjectsMapTable];
        _views = [NSMutableArray arrayWithCapacity:kSpecCount];
        _customOffsets = [NSMutableDictionary new];

        for (NSInteger i = 0; i < kSpecCount; ++i) {
            T4ControlView *cv = [[T4ControlView alloc] initWithSpec:&kSpecs[i] index:i];
            cv.accessibilityIdentifier = [NSString stringWithUTF8String:kSpecs[i].cid];
            [_views addObject:cv];
            [self addSubview:cv];
        }

        [self buildPhoneDrawer];
        [self buildEditorOverlay];
        [self reloadPreferencesFromDefaults];
        [self applyVisibilityForActiveContextAnimated:NO];
    }
    return self;
}

- (void)buildPhoneDrawer {
    _phoneDrawer = [UIView new];
    _phoneDrawer.hidden = YES;
    _phoneDrawer.backgroundColor = T4Ink(0x10191B, 0.92);
    _phoneDrawer.layer.cornerRadius = 16;
    _phoneDrawer.layer.borderWidth = 1.0;
    _phoneDrawer.layer.borderColor = T4Ink(0xE5DECA, 0.24).CGColor;
    _phoneDrawer.accessibilityIdentifier = @"touch.phoneDrawer";
    [self addSubview:_phoneDrawer];

    UILabel *title = [UILabel new];
    title.text = @"Telefon";
    title.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    title.textColor = T4Ink(0xE6B56B, 0.95);
    title.frame = CGRectMake(14, 10, 100, 20);
    [_phoneDrawer addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(146, 6, 32, 28);
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    closeBtn.tintColor = T4Ink(0xABB7B5, 0.9);
    [closeBtn addTarget:self action:@selector(togglePhoneDrawer) forControlEvents:UIControlEventTouchUpInside];
    [_phoneDrawer addSubview:closeBtn];

    struct { const char *sym; uint16_t mask; CGRect r; uint32_t bg; } btns[] = {
        {"chevron.up",    0x0001, CGRectMake(68, 40, 48, 40),  0x243236},
        {"chevron.left",  0x0004, CGRectMake(16, 84, 48, 40),  0x243236},
        {"chevron.right", 0x0008, CGRectMake(120, 84, 48, 40), 0x243236},
        {"chevron.down",  0x0002, CGRectMake(68, 128, 48, 40), 0x243236},
        {"checkmark",     0x1000, CGRectMake(16, 176, 72, 40), 0x2B4D3E},
        {"xmark",         0x2000, CGRectMake(96, 176, 72, 40), 0x4E2B29},
    };
    _phoneButtons = [NSMutableArray new];
    for (int i = 0; i < 6; ++i) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = btns[i].r;
        b.tag = btns[i].mask;
        b.backgroundColor = T4Ink(btns[i].bg, 0.92);
        b.layer.cornerRadius = 8;
        b.layer.borderWidth = 1;
        b.layer.borderColor = T4Ink(0xE5DECA, 0.20).CGColor;
        b.tintColor = T4Ink(0xE5DECA, 0.95);
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
        [b setImage:[UIImage systemImageNamed:[NSString stringWithUTF8String:btns[i].sym] withConfiguration:cfg] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(phoneButtonDown:) forControlEvents:UIControlEventTouchDown];
        [b addTarget:self action:@selector(phoneButtonUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_phoneDrawer addSubview:b];
        [_phoneButtons addObject:b];
    }
}

- (void)buildEditorOverlay {
    _editorGridView = [UIView new];
    _editorGridView.hidden = YES;
    _editorGridView.userInteractionEnabled = NO;
    CAShapeLayer *gridLayer = [CAShapeLayer layer];
    gridLayer.strokeColor = T4Ink(0xE5DECA, 0.08).CGColor;
    gridLayer.lineWidth = 1.0;
    gridLayer.name = @"t4Grid";
    [_editorGridView.layer addSublayer:gridLayer];
    [self insertSubview:_editorGridView atIndex:0];

    _editorPanel = [UIView new];
    _editorPanel.hidden = YES;
    _editorPanel.backgroundColor = T4Ink(0x10191B, 0.94);
    _editorPanel.layer.cornerRadius = 14;
    _editorPanel.layer.borderWidth = 1.0;
    _editorPanel.layer.borderColor = T4Ink(0xE6B56B, 0.55).CGColor;
    _editorPanel.accessibilityIdentifier = @"touch.editorPanel";
    [self addSubview:_editorPanel];

    _editorModeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Yaya Düzeni", @"Araç Düzeni"]];
    _editorModeSeg.selectedSegmentIndex = 0;
    _editorModeSeg.selectedSegmentTintColor = T4Ink(0xE6B56B, 1.0);
    [_editorModeSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: T4Ink(0xE5DECA, 0.9)} forState:UIControlStateNormal];
    [_editorModeSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: T4Ink(0x10191B, 1.0)} forState:UIControlStateSelected];
    [_editorModeSeg addTarget:self action:@selector(editorModeChanged) forControlEvents:UIControlEventValueChanged];
    [_editorPanel addSubview:_editorModeSeg];

    _editorSteerSeg = [[UISegmentedControl alloc] initWithItems:@[@"Simit", @"Oklar", @"Stick", @"Eğim"]];
    _editorSteerSeg.selectedSegmentIndex = 0;
    _editorSteerSeg.selectedSegmentTintColor = T4Ink(0xC99755, 1.0);
    [_editorSteerSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: T4Ink(0xE5DECA, 0.9)} forState:UIControlStateNormal];
    [_editorSteerSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: T4Ink(0x10191B, 1.0)} forState:UIControlStateSelected];
    [_editorSteerSeg addTarget:self action:@selector(editorSteerChanged) forControlEvents:UIControlEventValueChanged];
    [_editorPanel addSubview:_editorSteerSeg];

    _editorScaleLabel = [UILabel new];
    _editorScaleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    _editorScaleLabel.textColor = T4Ink(0xABB7B5, 1.0);
    [_editorPanel addSubview:_editorScaleLabel];

    _editorOpacityLabel = [UILabel new];
    _editorOpacityLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    _editorOpacityLabel.textColor = T4Ink(0xABB7B5, 1.0);
    [_editorPanel addSubview:_editorOpacityLabel];

    UIButton *scaleMinus = [self editorMiniButton:@"−" action:@selector(decreaseScale)];
    UIButton *scalePlus = [self editorMiniButton:@"+" action:@selector(increaseScale)];
    UIButton *opMinus = [self editorMiniButton:@"−" action:@selector(decreaseOpacity)];
    UIButton *opPlus = [self editorMiniButton:@"+" action:@selector(increaseOpacity)];
    scaleMinus.tag = 101; scalePlus.tag = 102;
    opMinus.tag = 103; opPlus.tag = 104;
    [_editorPanel addSubview:scaleMinus];
    [_editorPanel addSubview:scalePlus];
    [_editorPanel addSubview:opMinus];
    [_editorPanel addSubview:opPlus];

    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [resetBtn setTitle:@"Sıfırla" forState:UIControlStateNormal];
    resetBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    resetBtn.tintColor = T4Ink(0xE5DECA, 0.9);
    resetBtn.backgroundColor = T4Ink(0x243236, 0.9);
    resetBtn.layer.cornerRadius = 8;
    resetBtn.tag = 105;
    [resetBtn addTarget:self action:@selector(resetLayoutToDefaults) forControlEvents:UIControlEventTouchUpInside];
    [_editorPanel addSubview:resetBtn];

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [doneBtn setTitle:@"Kaydet" forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    doneBtn.tintColor = T4Ink(0x10191B, 1.0);
    doneBtn.backgroundColor = T4Ink(0xE6B56B, 1.0);
    doneBtn.layer.cornerRadius = 8;
    doneBtn.tag = 106;
    [doneBtn addTarget:self action:@selector(finishEditingLayout) forControlEvents:UIControlEventTouchUpInside];
    [_editorPanel addSubview:doneBtn];
}

- (UIButton *)editorMiniButton:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightBold];
    b.tintColor = T4Ink(0xE5DECA, 1.0);
    b.backgroundColor = T4Ink(0x243236, 0.95);
    b.layer.cornerRadius = 6;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)reloadPreferencesFromDefaults {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([d objectForKey:kPrefModeOverride])
        _modeOverride = (Theft4TouchModeOverride)[d integerForKey:kPrefModeOverride];
    if ([d objectForKey:kPrefSteeringStyle])
        _steeringStyle = (Theft4SteeringStyle)[d integerForKey:kPrefSteeringStyle];
    _hapticsEnabled = ![d objectForKey:kPrefHaptics] || [d boolForKey:kPrefHaptics];
    _gyroAimEnabled = [d boolForKey:kPrefGyroAim];
    _dynamicLeftStick = ![d objectForKey:kPrefDynamicStick] || [d boolForKey:kPrefDynamicStick];
    if ([d objectForKey:kPrefScale])
        _controlScale = MAX(0.75, MIN(1.35, [d doubleForKey:kPrefScale]));
    if ([d objectForKey:kPrefOpacity])
        _controlOpacity = MAX(0.35, MIN(1.0, [d doubleForKey:kPrefOpacity]));
    NSDictionary *saved = [d dictionaryForKey:kPrefCustomLayout];
    [_customOffsets removeAllObjects];
    if ([saved isKindOfClass:NSDictionary.class]) {
        [_customOffsets addEntriesFromDictionary:saved];
    }
    _editorSteerSeg.selectedSegmentIndex = _steeringStyle;
    [self refreshEditorLabels];
    [self updateModeLabel];
    [self applyVisibilityForActiveContextAnimated:NO];
    [self setNeedsLayout];
}

- (void)saveCustomLayout {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setObject:_customOffsets forKey:kPrefCustomLayout];
    [d setDouble:_controlScale forKey:kPrefScale];
    [d setDouble:_controlOpacity forKey:kPrefOpacity];
    [d setInteger:_steeringStyle forKey:kPrefSteeringStyle];
    [d setInteger:_modeOverride forKey:kPrefModeOverride];
}

- (void)resetLayoutToDefaults {
    [_customOffsets removeAllObjects];
    _controlScale = 1.0;
    _controlOpacity = 0.82;
    [self saveCustomLayout];
    [self refreshEditorLabels];
    [self setNeedsLayout];
}

- (void)refreshEditorLabels {
    _editorScaleLabel.text = [NSString stringWithFormat:@"Boyut: %d%%", (int)lround(_controlScale * 100)];
    _editorOpacityLabel.text = [NSString stringWithFormat:@"Opaklık: %d%%", (int)lround(_controlOpacity * 100)];
}

- (void)decreaseScale { _controlScale = MAX(0.75, _controlScale - 0.05); [self refreshEditorLabels]; [self saveCustomLayout]; [self setNeedsLayout]; }
- (void)increaseScale { _controlScale = MIN(1.35, _controlScale + 0.05); [self refreshEditorLabels]; [self saveCustomLayout]; [self setNeedsLayout]; }
- (void)decreaseOpacity { _controlOpacity = MAX(0.35, _controlOpacity - 0.08); [self refreshEditorLabels]; [self saveCustomLayout]; self.alpha = _controlOpacity; }
- (void)increaseOpacity { _controlOpacity = MIN(1.00, _controlOpacity + 0.08); [self refreshEditorLabels]; [self saveCustomLayout]; self.alpha = _controlOpacity; }
- (void)editorModeChanged {
    _editorPreviewMode = _editorModeSeg.selectedSegmentIndex;
    [self applyVisibilityForActiveContextAnimated:NO];
    [self setNeedsLayout];
}
- (void)editorSteerChanged {
    _steeringStyle = (Theft4SteeringStyle)_editorSteerSeg.selectedSegmentIndex;
    [self saveCustomLayout];
    [self applyVisibilityForActiveContextAnimated:NO];
    [self setNeedsLayout];
}
- (void)finishEditingLayout {
    [self saveCustomLayout];
    self.editingLayout = NO;
    if (_onFinishEditing) _onFinishEditing();
}

- (void)setEditingLayout:(BOOL)editingLayout {
    if (_editingLayout == editingLayout) return;
    _editingLayout = editingLayout;
    [self releaseAllTouches];
    _editorPanel.hidden = !editingLayout;
    _editorGridView.hidden = !editingLayout;
    if (editingLayout) {
        self.alpha = _controlOpacity;
        _editorPreviewMode = (_activeGameplayGroup == T4GroupDriving) ? 1 : 0;
        _editorModeSeg.selectedSegmentIndex = _editorPreviewMode;
        _editorSteerSeg.selectedSegmentIndex = _steeringStyle;
        [self refreshEditorLabels];
    }
    [self applyVisibilityForActiveContextAnimated:YES];
    [self setNeedsLayout];
}

- (void)setPhoneDrawerOpen:(BOOL)open {
    if (_phoneDrawerOpen == open) return;
    _phoneDrawerOpen = open;
    _phoneDrawer.hidden = !open;
    if (open) {
        // Opening Niko's phone pulses D-Pad Up for 90 ms to bring up the handset.
        _phonePulseButtons = 0x0001;
        _phonePulseUntil = CACurrentMediaTime() + 0.09;
    } else {
        _phonePulseButtons = 0;
    }
    [self setNeedsLayout];
}

- (void)togglePhoneDrawer {
    [self setPhoneDrawerOpen:!_phoneDrawerOpen];
}

- (void)phoneButtonDown:(UIButton *)sender {
    _phonePulseButtons |= (uint16_t)sender.tag;
    _phonePulseUntil = CACurrentMediaTime() + 60.0;
    [self triggerButtonHaptic];
    [self publishButtonsAndMovement];
}

- (void)phoneButtonUp:(UIButton *)sender {
    _phonePulseButtons &= ~(uint16_t)sender.tag;
    [self publishButtonsAndMovement];
}

- (void)setModeOverride:(Theft4TouchModeOverride)modeOverride {
    _modeOverride = modeOverride;
    [NSUserDefaults.standardUserDefaults setInteger:modeOverride forKey:kPrefModeOverride];
    [self updateModeLabel];
    [self applyVisibilityForActiveContextAnimated:YES];
}

- (void)setSteeringStyle:(Theft4SteeringStyle)steeringStyle {
    _steeringStyle = steeringStyle;
    _editorSteerSeg.selectedSegmentIndex = steeringStyle;
    [self applyVisibilityForActiveContextAnimated:NO];
    [self updateMotionMonitoring];
}

- (void)setGyroAimEnabled:(BOOL)gyroAimEnabled {
    _gyroAimEnabled = gyroAimEnabled;
    [self updateMotionMonitoring];
}

- (void)updateModeLabel {
    NSInteger modeIdx = [self specIndexForId:"util.mode"];
    if (modeIdx < 0) return;
    T4ControlView *v = _views[modeIdx];
    switch (_modeOverride) {
        case Theft4TouchModeOverrideAuto:
            v.captionLabel.text = (_activeGameplayGroup == T4GroupDriving) ? @"Oto:Araç" : @"Oto:Yaya";
            break;
        case Theft4TouchModeOverrideOnFoot:
            v.captionLabel.text = @"Yaya";
            break;
        case Theft4TouchModeOverrideDriving:
            v.captionLabel.text = @"Araç";
            break;
    }
}

- (NSInteger)specIndexForId:(const char *)cid {
    for (NSInteger i = 0; i < kSpecCount; ++i) {
        if (strcmp(kSpecs[i].cid, cid) == 0) return i;
    }
    return -1;
}

- (T4Group)effectiveGameplayGroup {
    if (_editingLayout) {
        return _editorPreviewMode == 1 ? T4GroupDriving : T4GroupOnFoot;
    }
    if (_modeOverride == Theft4TouchModeOverrideOnFoot) return T4GroupOnFoot;
    if (_modeOverride == Theft4TouchModeOverrideDriving) return T4GroupDriving;
    if (_liveContext == THEFT4_TOUCH_CTX_MENU) return T4GroupMenu;
    if (_liveContext >= THEFT4_TOUCH_CTX_VEHICLE_AUTO && _liveContext <= THEFT4_TOUCH_CTX_VEHICLE_HELI)
        return T4GroupDriving;
    return T4GroupOnFoot;
}

- (BOOL)isSpecVisible:(NSInteger)index {
    const T4Spec *spec = &kSpecs[index];
    T4Group activeGroup = [self effectiveGameplayGroup];
    if (spec->group == T4GroupUtility) return YES;
    if (spec->group != activeGroup) return NO;
    if (activeGroup == T4GroupDriving) {
        if (spec->kind == T4KindSteeringWheel) return _steeringStyle == Theft4SteeringStyleWheel;
        if (spec->kind == T4KindSteerLeft || spec->kind == T4KindSteerRight)
            return _steeringStyle == Theft4SteeringStyleButtons;
        if (spec->kind == T4KindMoveStick) return _steeringStyle == Theft4SteeringStyleStick;
        if (spec->kind == T4KindTiltBar) return _steeringStyle == Theft4SteeringStyleTilt;
        if (strcmp(spec->cid, "drv.horn") == 0) return _steeringStyle != Theft4SteeringStyleWheel;
    }
    return YES;
}

- (void)applyVisibilityForActiveContextAnimated:(BOOL)animated {
    _activeGameplayGroup = [self effectiveGameplayGroup];
    [self updateModeLabel];
    void (^apply)(void) = ^{
        for (NSInteger i = 0; i < kSpecCount; ++i) {
            BOOL show = [self isSpecVisible:i];
            self->_views[i].hidden = !show;
            self->_views[i].alpha = show ? 1.0 : 0.0;
        }
    };
    if (animated) {
        [UIView animateWithDuration:0.18 animations:apply];
    } else {
        apply();
    }
}

- (void)setPreviewThrottleRatio:(CGFloat)previewThrottleRatio {
    _previewThrottleRatio = previewThrottleRatio;
    NSInteger idx = [self specIndexForId:"drv.gas"];
    if (idx >= 0) _views[idx].fillRatio = previewThrottleRatio;
}

- (void)setPreviewWheelAngle:(CGFloat)previewWheelAngle {
    _previewWheelAngle = previewWheelAngle;
    NSInteger idx = [self specIndexForId:"drv.wheel"];
    if (idx >= 0) _views[idx].wheelRadians = previewWheelAngle;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGRectEqualToRect(_lastBounds, self.bounds) ||
        !UIEdgeInsetsEqualToEdgeInsets(_lastInsets, self.safeAreaInsets)) {
        [self releaseAllTouches];
        _lastBounds = self.bounds;
        _lastInsets = self.safeAreaInsets;
    }
    CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    if (area.size.width <= 0 || area.size.height <= 0) return;

    for (NSInteger i = 0; i < kSpecCount; ++i) {
        const T4Spec *spec = &kSpecs[i];
        CGFloat nx = spec->x, ny = spec->y;
        NSString *key = [NSString stringWithUTF8String:spec->cid];
        NSArray<NSNumber *> *custom = _customOffsets[key];
        if (custom.count == 2) {
            nx = custom[0].doubleValue;
            ny = custom[1].doubleValue;
        }
        CGFloat scale = (spec->group == T4GroupUtility) ? 1.0 : _controlScale;
        // Scale down gently on compact iPhone screens to avoid crowding
        CGFloat compact = (area.size.height < 430) ? 0.88 : 1.0;
        CGFloat w = spec->w * scale * compact;
        CGFloat h = spec->h * scale * compact;
        if (spec->group == T4GroupUtility) { w = spec->w; h = spec->h; }
        CGFloat px = area.origin.x + nx * area.size.width;
        CGFloat py = area.origin.y + ny * area.size.height;
        px = MAX(area.origin.x, MIN(CGRectGetMaxX(area) - w, px));
        py = MAX(area.origin.y, MIN(CGRectGetMaxY(area) - h, py));
        _views[i].frame = CGRectMake(px, py, w, h);
    }

    // Utility bar centered cleanly near top safe-area edge
    CGFloat utilTotalW = 40 + 40 + 40 + 40 + 68 + 40 + 5 * 4;
    CGFloat ux = area.origin.x + (area.size.width - utilTotalW) * 0.5;
    CGFloat uy = area.origin.y + 6;
    const char *utilIds[] = {"util.menu", "util.map", "util.cam", "util.phone", "util.mode", "util.edit"};
    for (int u = 0; u < 6; ++u) {
        NSInteger idx = [self specIndexForId:utilIds[u]];
        if (idx >= 0) {
            CGFloat uw = kSpecs[idx].w;
            _views[idx].frame = CGRectMake(ux, uy, uw, 32);
            ux += uw + 4;
        }
    }

    // Phone Drawer bottom-right inside safe area
    _phoneDrawer.frame = CGRectMake(CGRectGetMaxX(area) - 196, CGRectGetMaxY(area) - 240, 184, 228);

    // Editor Panel & Alignment Grid
    _editorGridView.frame = area;
    for (CALayer *sub in _editorGridView.layer.sublayers) {
        if ([sub.name isEqualToString:@"t4Grid"] && [sub isKindOfClass:CAShapeLayer.class]) {
            CAShapeLayer *gl = (CAShapeLayer *)sub;
            gl.frame = _editorGridView.bounds;
            UIBezierPath *gp = [UIBezierPath bezierPath];
            for (CGFloat gx = 24; gx < area.size.width; gx += 24) {
                [gp moveToPoint:CGPointMake(gx, 0)];
                [gp addLineToPoint:CGPointMake(gx, area.size.height)];
            }
            for (CGFloat gy = 24; gy < area.size.height; gy += 24) {
                [gp moveToPoint:CGPointMake(0, gy)];
                [gp addLineToPoint:CGPointMake(area.size.width, gy)];
            }
            gl.path = gp.CGPath;
        }
    }
    CGFloat epW = MIN(area.size.width - 24, 420);
    _editorPanel.frame = CGRectMake(area.origin.x + (area.size.width - epW) * 0.5, area.origin.y + 48, epW, 132);
    _editorModeSeg.frame = CGRectMake(12, 10, epW - 24, 28);
    _editorSteerSeg.frame = CGRectMake(12, 44, epW - 24, 26);

    CGFloat half = (epW - 36) * 0.5;
    _editorScaleLabel.frame = CGRectMake(12, 76, half - 60, 22);
    [_editorPanel viewWithTag:101].frame = CGRectMake(12 + half - 58, 76, 26, 22);
    [_editorPanel viewWithTag:102].frame = CGRectMake(12 + half - 28, 76, 26, 22);

    CGFloat rightX = 24 + half;
    _editorOpacityLabel.frame = CGRectMake(rightX, 76, half - 60, 22);
    [_editorPanel viewWithTag:103].frame = CGRectMake(rightX + half - 58, 76, 26, 22);
    [_editorPanel viewWithTag:104].frame = CGRectMake(rightX + half - 28, 76, 26, 22);

    [_editorPanel viewWithTag:105].frame = CGRectMake(12, 102, 88, 24);
    [_editorPanel viewWithTag:106].frame = CGRectMake(epW - 108, 102, 96, 24);
}

- (void)setActive:(BOOL)active {
    if (_active == active) return;
    _active = active;
    self.hidden = !active;
    self.alpha = _controlOpacity;
    [self releaseAllTouches];
    [_displayLink invalidate];
    _displayLink = nil;
    [self updateMotionMonitoring];
    if (active) {
        _lastTick = CACurrentMediaTime();
        _lastTouchTime = _lastTick;
        _lightImpact = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        _heavyImpact = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
        _selectionHaptic = [UISelectionFeedbackGenerator new];
        [_lightImpact prepare];
        [_selectionHaptic prepare];

        T4DisplayLinkProxy *proxy = [T4DisplayLinkProxy new];
        proxy.target = self;
        _displayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(tickDisplayLink:)];
        [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else {
        _lightImpact = nil;
        _heavyImpact = nil;
        _selectionHaptic = nil;
    }
}

- (void)updateMotionMonitoring {
    BOOL needMotion = _active && (_gyroAimEnabled || _steeringStyle == Theft4SteeringStyleTilt);
    if (needMotion) {
        if (!_motionManager) _motionManager = [CMMotionManager new];
        if (_motionManager.isDeviceMotionAvailable && !_motionManager.isDeviceMotionActive) {
            _motionManager.deviceMotionUpdateInterval = 1.0 / 60.0;
            [_motionManager startDeviceMotionUpdates];
        }
    } else if (_motionManager.isDeviceMotionActive) {
        [_motionManager stopDeviceMotionUpdates];
    }
}

- (void)releaseAllTouches {
    [_captures removeAllObjects];
    _lookDelta = CGPointZero;
    _lookX = _lookY = 0;
    _sprintLatched = NO;
    _wheelNorm = 0;
    _steerButtonRamp = 0;
    _gasRamp = 0;
    _brakeRamp = 0;
    _pedalTouchGas = -1;
    _pedalTouchBrake = -1;
    _hadGasTouch = NO;
    _hadBrakeTouch = NO;
    _phonePulseButtons = 0;
    theft4_touch_reset();

    for (NSInteger i = 0; i < kSpecCount; ++i) {
        T4ControlView *v = _views[i];
        [v setPressedVisual:NO latched:NO editing:_editingLayout];
        if (kSpecs[i].kind == T4KindMoveStick) {
            v.knobView.center = CGPointMake(v.bounds.size.width * 0.5, v.bounds.size.height * 0.5);
        } else if (kSpecs[i].kind == T4KindSteeringWheel || kSpecs[i].kind == T4KindTiltBar) {
            v.wheelRadians = (_previewWheelAngle != 0 && strcmp(kSpecs[i].cid, "drv.wheel") == 0)
                ? _previewWheelAngle : 0;
        } else if (kSpecs[i].kind == T4KindPedalGas || kSpecs[i].kind == T4KindPedalBrake) {
            v.fillRatio = (_previewThrottleRatio > 0 && strcmp(kSpecs[i].cid, "drv.gas") == 0)
                ? _previewThrottleRatio : 0;
        }
    }
}

- (void)triggerButtonHaptic {
    if (_hapticsEnabled) [_lightImpact impactOccurredWithIntensity:0.55];
}

#pragma mark - Touch Handling

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_active) return;
    _lastTouchTime = CACurrentMediaTime();
    if (self.alpha < _controlOpacity - 0.02 && !_editingLayout) {
        [UIView animateWithDuration:0.12 animations:^{ self.alpha = self->_controlOpacity; }];
    }

    for (UITouch *touch in touches) {
        CGPoint p = [touch locationInView:self];

        if (_editingLayout) {
            // Find topmost visible draggable control
            NSInteger hit = -1;
            for (NSInteger i = kSpecCount - 1; i >= 0; --i) {
                if (!_views[i].hidden && kSpecs[i].group != T4GroupUtility &&
                    CGRectContainsPoint(CGRectInset(_views[i].frame, -6, -6), p)) {
                    hit = i;
                    break;
                }
            }
            if (hit >= 0) {
                NSMutableDictionary *info = [@{
                    @"idx": @(hit),
                    @"startTouch": [NSValue valueWithCGPoint:p],
                    @"startOrigin": [NSValue valueWithCGPoint:_views[hit].frame.origin]
                } mutableCopy];
                [_captures setObject:info forKey:touch];
            }
            continue;
        }

        NSInteger capture = -1; // -1 = swipe-to-look
        for (NSInteger i = kSpecCount - 1; i >= 0; --i) {
            if (_views[i].hidden) continue;
            if (CGRectContainsPoint(CGRectInset(_views[i].frame, -6, -6), p)) {
                capture = i;
                break;
            }
        }

        // Utility buttons handle instant toggle actions on touch down
        if (capture >= 0) {
            const T4Spec *spec = &kSpecs[capture];
            if (spec->kind == T4KindUtilityTogglePhone) {
                [self triggerButtonHaptic];
                [self togglePhoneDrawer];
                continue;
            }
            if (spec->kind == T4KindUtilityCycleMode) {
                [self triggerButtonHaptic];
                [self setModeOverride:(Theft4TouchModeOverride)((_modeOverride + 1) % 3)];
                continue;
            }
            if (spec->kind == T4KindUtilityEdit) {
                [self triggerButtonHaptic];
                [self setEditingLayout:YES];
                continue;
            }
            if (spec->kind == T4KindUtilityPauseMenu) {
                [self triggerButtonHaptic];
                if (_onPauseMenuRequested) _onPauseMenuRequested();
                continue;
            }
        }

        // Dynamic Left Stick: capture unoccupied touch on left 42% lower area
        if (capture == -1 && _dynamicLeftStick) {
            CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
            NSInteger stickIdx = [self specIndexForId:(_activeGameplayGroup == T4GroupDriving) ? "drv.stick" : "foot.stick"];
            if (stickIdx >= 0 && !_views[stickIdx].hidden &&
                p.x < area.origin.x + area.size.width * 0.42 &&
                p.y > area.origin.y + area.size.height * 0.25) {
                // Only if no other touch already owns the stick
                BOOL stickTaken = NO;
                for (UITouch *t in _captures) {
                    NSMutableDictionary *existing = [_captures objectForKey:t];
                    if (existing && [existing[@"idx"] integerValue] == stickIdx) { stickTaken = YES; break; }
                }
                if (!stickTaken) {
                    capture = stickIdx;
                    CGFloat r = _views[stickIdx].bounds.size.width * 0.5;
                    _views[stickIdx].center = CGPointMake(
                        MAX(area.origin.x + r, MIN(area.origin.x + area.size.width * 0.44 - r, p.x)),
                        MAX(area.origin.y + r + 36, MIN(CGRectGetMaxY(area) - r, p.y)));
                }
            }
        }

        if (capture >= 0) {
            [self triggerButtonHaptic];
        }
        NSMutableDictionary *info = [@{@"idx": @(capture)} mutableCopy];
        if (capture >= 0 && kSpecs[capture].kind == T4KindDualPrevNext) {
            BOOL rightHalf = p.x >= CGRectGetMidX(_views[capture].frame);
            info[@"rightHalf"] = @(rightHalf);
        }
        [_captures setObject:info forKey:touch];
    }
    [self publishButtonsAndMovement];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_active) return;
    _lastTouchTime = CACurrentMediaTime();

    for (UITouch *touch in touches) {
        NSMutableDictionary *info = [_captures objectForKey:touch];
        if (!info) continue;
        NSInteger idx = [info[@"idx"] integerValue];
        CGPoint p = [touch locationInView:self];

        if (_editingLayout && idx >= 0) {
            CGPoint st = [info[@"startTouch"] CGPointValue];
            CGPoint so = [info[@"startOrigin"] CGPointValue];
            CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
            CGSize sz = _views[idx].frame.size;
            CGFloat nx = round((so.x + (p.x - st.x)) / 4.0) * 4.0;
            CGFloat ny = round((so.y + (p.y - st.y)) / 4.0) * 4.0;
            nx = MAX(area.origin.x, MIN(CGRectGetMaxX(area) - sz.width, nx));
            ny = MAX(area.origin.y, MIN(CGRectGetMaxY(area) - sz.height, ny));
            _views[idx].frame = CGRectMake(nx, ny, sz.width, sz.height);
            NSString *key = [NSString stringWithUTF8String:kSpecs[idx].cid];
            _customOffsets[key] = @[
                @((nx - area.origin.x) / MAX(1.0, area.size.width)),
                @((ny - area.origin.y) / MAX(1.0, area.size.height))
            ];
            continue;
        }

        if (idx == -1 || (idx >= 0 && kSpecs[idx].forwardLookSwipe)) {
            CGPoint prev = [touch previousLocationInView:self];
            _lookDelta.x += p.x - prev.x;
            _lookDelta.y += p.y - prev.y;
        }
    }
    if (!_editingLayout) [self publishButtonsAndMovement];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        NSMutableDictionary *info = [_captures objectForKey:touch];
        if (info) {
            NSInteger idx = [info[@"idx"] integerValue];
            if (idx == -1) {
                _lookDelta = CGPointZero;
                _lookX = _lookY = 0;
            } else if (idx >= 0 && kSpecs[idx].kind == T4KindMoveStick && _dynamicLeftStick) {
                // Restore stick back to default/custom resting frame on release
                [self setNeedsLayout];
            }
            [_captures removeObjectForKey:touch];
        }
    }
    if (_editingLayout) {
        [self saveCustomLayout];
    } else {
        [self publishButtonsAndMovement];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self touchesEnded:touches withEvent:event];
}

#pragma mark - State Evaluation

- (theft4_touch_pad)evaluatePadStateWithDt:(double)dt {
    theft4_touch_pad state = {0};
    if (_editingLayout) return state;

    BOOL pressedMask[sizeof(kSpecs) / sizeof(kSpecs[0])];
    memset(pressedMask, 0, sizeof(pressedMask));

    BOOL hadWheelTouch = NO;
    BOOL hadSteerLeft = NO;
    BOOL hadSteerRight = NO;
    _hadGasTouch = NO;
    _hadBrakeTouch = NO;
    _pedalTouchGas = -1;
    _pedalTouchBrake = -1;

    BOOL stickActive = NO;

    for (UITouch *touch in _captures) {
        NSMutableDictionary *info = [_captures objectForKey:touch];
        NSInteger i = [info[@"idx"] integerValue];
        if (i < 0 || i >= kSpecCount || _views[i].hidden) continue;
        const T4Spec *spec = &kSpecs[i];
        CGPoint p = [touch locationInView:self];

        if (spec->kind == T4KindMoveStick) {
            stickActive = YES;
            pressedMask[i] = YES;
            T4ControlView *v = _views[i];
            CGPoint center = v.center;
            CGFloat radius = MAX(1.0, v.bounds.size.width * 0.46);
            CGFloat x = (p.x - center.x) / radius;
            CGFloat y = (center.y - p.y) / radius;
            CGFloat mag = hypot(x, y);
            CGFloat strength = MIN(1.0, MAX(0.0, (mag - 0.12) / 0.88));
            CGFloat nx = mag > 0 ? (x / mag) * strength : 0;
            CGFloat ny = mag > 0 ? (y / mag) * strength : 0;
            state.lx = (int16_t)lround(nx * 32767.0);
            state.ly = (int16_t)lround(ny * 32767.0);
            CGFloat clampedMag = MIN(1.0, mag);
            CGFloat kx = mag > 0 ? (x / mag) * clampedMag : 0;
            CGFloat ky = mag > 0 ? (y / mag) * clampedMag : 0;
            v.knobView.center = CGPointMake(
                v.bounds.size.width * 0.5 + kx * radius * 0.65,
                v.bounds.size.height * 0.5 - ky * radius * 0.65);

            // Upward Sprint-Latch in On-Foot mode
            if (_activeGameplayGroup == T4GroupOnFoot) {
                if (mag > 1.18 && y > 0.55) {
                    if (!_sprintLatched && _hapticsEnabled) [_selectionHaptic selectionChanged];
                    _sprintLatched = YES;
                } else if (mag < 0.50) {
                    _sprintLatched = NO;
                }
            }
        } else if (spec->kind == T4KindSteeringWheel) {
            hadWheelTouch = YES;
            pressedMask[i] = YES;
            T4ControlView *v = _views[i];
            CGPoint c = v.center;
            CGFloat dist = hypot(p.x - c.x, p.y - c.y);
            if (dist < v.bounds.size.width * 0.22) {
                // Center hub triggers horn (L3)
                state.buttons |= spec->button;
            } else {
                CGFloat halfW = MAX(24.0, v.bounds.size.width * 0.55);
                CGFloat raw = MAX(-1.0, MIN(1.0, (p.x - c.x) / halfW));
                _wheelNorm = raw;
                // Cubic curve gives gentle center control for GTA IV suspension
                CGFloat curved = 0.65 * raw + 0.35 * raw * raw * raw;
                state.lx = (int16_t)lround(curved * 32767.0);
                v.wheelRadians = raw * 1.12; // ~64 deg visual lock
            }
        } else if (spec->kind == T4KindSteerLeft) {
            hadSteerLeft = YES;
            pressedMask[i] = YES;
        } else if (spec->kind == T4KindSteerRight) {
            hadSteerRight = YES;
            pressedMask[i] = YES;
        } else if (spec->kind == T4KindPedalGas) {
            _hadGasTouch = YES;
            pressedMask[i] = YES;
            CGRect fr = _views[i].frame;
            // Slide vertically along pedal to vary analog gas pressure (0.38..1.0)
            CGFloat relY = 1.0 - MAX(0.0, MIN(1.0, (p.y - fr.origin.y) / MAX(1.0, fr.size.height)));
            _pedalTouchGas = 0.42 + 0.58 * relY;
        } else if (spec->kind == T4KindPedalBrake) {
            _hadBrakeTouch = YES;
            pressedMask[i] = YES;
            CGRect fr = _views[i].frame;
            CGFloat relY = 1.0 - MAX(0.0, MIN(1.0, (p.y - fr.origin.y) / MAX(1.0, fr.size.height)));
            _pedalTouchBrake = 0.42 + 0.58 * relY;
        } else if (spec->kind == T4KindDualPrevNext) {
            pressedMask[i] = YES;
            BOOL rightHalf = [info[@"rightHalf"] boolValue];
            state.buttons |= rightHalf ? spec->secondaryButton : spec->button;
        } else if (CGRectContainsPoint(CGRectInset(_views[i].frame, -14, -14), p)) {
            pressedMask[i] = YES;
            state.buttons |= spec->button;
            if (spec->trigger == 1) state.left_trigger = 255;
            if (spec->trigger == 2) state.right_trigger = 255;
        }
    }

    if (!stickActive) _sprintLatched = NO;
    if (_sprintLatched && _activeGameplayGroup == T4GroupOnFoot) {
        state.buttons |= 0x1000; // A (Sprint)
    }

    // Steering wheel return-to-center spring
    if (!hadWheelTouch && _steeringStyle == Theft4SteeringStyleWheel && _activeGameplayGroup == T4GroupDriving) {
        _wheelNorm *= MAX(0.0, 1.0 - dt * 11.0);
        if (fabs(_wheelNorm) < 0.02) _wheelNorm = 0;
        NSInteger wIdx = [self specIndexForId:"drv.wheel"];
        if (wIdx >= 0) {
            _views[wIdx].wheelRadians = (_wheelNorm == 0 && _previewWheelAngle != 0)
                ? _previewWheelAngle : (_wheelNorm * 1.12);
        }
        if (_wheelNorm != 0) {
            CGFloat curved = 0.65 * _wheelNorm + 0.35 * _wheelNorm * _wheelNorm * _wheelNorm;
            state.lx = (int16_t)lround(curved * 32767.0);
        }
    }

    // Steering buttons smooth analog ramp (90 ms to full lock)
    if (_steeringStyle == Theft4SteeringStyleButtons && _activeGameplayGroup == T4GroupDriving) {
        CGFloat target = (hadSteerRight ? 1.0 : 0.0) - (hadSteerLeft ? 1.0 : 0.0);
        CGFloat rate = dt * 10.5;
        if (_steerButtonRamp < target) _steerButtonRamp = MIN(target, _steerButtonRamp + rate);
        else if (_steerButtonRamp > target) _steerButtonRamp = MAX(target, _steerButtonRamp - rate * 1.35);
        if (fabs(_steerButtonRamp) > 0.01) {
            state.lx = (int16_t)lround(_steerButtonRamp * 32767.0);
        }
    }

    // Tilt steering via CoreMotion gravity vector
    if (_steeringStyle == Theft4SteeringStyleTilt && _activeGameplayGroup == T4GroupDriving && _motionManager.deviceMotion) {
        double g = _motionManager.deviceMotion.gravity.y;
        UIInterfaceOrientation ori = UIInterfaceOrientationLandscapeRight;
        if (@available(iOS 16.0, *)) {
            ori = self.window.windowScene.effectiveGeometry.interfaceOrientation;
        }
        if (ori == UIInterfaceOrientationLandscapeLeft) g = -g;
        CGFloat norm = MAX(-1.0, MIN(1.0, g * 2.1));
        if (fabs(norm) < 0.06) norm = 0;
        state.lx = (int16_t)lround(norm * 32767.0);
        NSInteger tIdx = [self specIndexForId:"drv.tilt"];
        if (tIdx >= 0) _views[tIdx].wheelRadians = norm;
    }

    // Analog Gas / Brake pedal ramp & fill visualization
    if (_activeGameplayGroup == T4GroupDriving) {
        CGFloat gasTarget = _hadGasTouch ? _pedalTouchGas : 0.0;
        CGFloat brakeTarget = _hadBrakeTouch ? _pedalTouchBrake : 0.0;
        CGFloat rampUp = dt * 7.5;
        CGFloat rampDn = dt * 11.0;
        _gasRamp = (_gasRamp < gasTarget) ? MIN(gasTarget, _gasRamp + rampUp) : MAX(gasTarget, _gasRamp - rampDn);
        _brakeRamp = (_brakeRamp < brakeTarget) ? MIN(brakeTarget, _brakeRamp + rampUp) : MAX(brakeTarget, _brakeRamp - rampDn);

        if (_gasRamp > 0.02) state.right_trigger = (uint8_t)lround(MAX(state.right_trigger, (uint8_t)(_gasRamp * 255.0)));
        if (_brakeRamp > 0.02) state.left_trigger = (uint8_t)lround(MAX(state.left_trigger, (uint8_t)(_brakeRamp * 255.0)));

        NSInteger gIdx = [self specIndexForId:"drv.gas"];
        if (gIdx >= 0) _views[gIdx].fillRatio = (_previewThrottleRatio > 0 && !_hadGasTouch) ? _previewThrottleRatio : _gasRamp;
        NSInteger bIdx = [self specIndexForId:"drv.brake"];
        if (bIdx >= 0) _views[bIdx].fillRatio = _brakeRamp;
    }

    // Phone Drawer / pulse injection
    if (_phonePulseButtons && CACurrentMediaTime() <= _phonePulseUntil) {
        state.buttons |= _phonePulseButtons;
    } else if (_phonePulseButtons) {
        _phonePulseButtons = 0;
    }

    // Update control visuals
    for (NSInteger i = 0; i < kSpecCount; ++i) {
        BOOL latched = (kSpecs[i].kind == T4KindMoveStick && _sprintLatched);
        [_views[i] setPressedVisual:pressedMask[i] latched:latched editing:_editingLayout];
    }

    return state;
}

- (void)publishButtonsAndMovement {
    theft4_touch_pad state = [self evaluatePadStateWithDt:1.0 / 60.0];
    state.rx = _lookX;
    state.ry = _lookY;
    theft4_touch_store(state);
}

- (void)tickDisplayLink:(CADisplayLink *)link {
    if (!_active) return;

    // Poll live guest context when in Auto mode
    theft4_touch_context_mode ctx = theft4_touch_get_context();
    if (ctx != _liveContext) {
        _liveContext = ctx;
        if (_modeOverride == Theft4TouchModeOverrideAuto && !_editingLayout) {
            [self applyVisibilityForActiveContextAnimated:YES];
        }
    }

    CFTimeInterval now = link.timestamp > 0 ? link.timestamp : CACurrentMediaTime();
    double elapsed = MAX(1.0 / 240.0, MIN(0.1, now - _lastTick));
    _lastTick = now;

    // Idle auto-fade after 4s of inactivity
    if (!_editingLayout && _captures.count == 0 && (now - _lastTouchTime) > 4.0) {
        CGFloat dimAlpha = MAX(0.28, _controlOpacity * 0.45);
        if (fabs(self.alpha - dimAlpha) > 0.02) {
            [UIView animateWithDuration:0.35 animations:^{ self.alpha = dimAlpha; }];
        }
    }

    theft4_touch_pad state = [self evaluatePadStateWithDt:elapsed];

    // Smooth camera look swipe + subtle acceleration curve
    double scale = 1.0 / (16.0 * elapsed * 60.0);
    double vx = _lookDelta.x * scale;
    double vy = -_lookDelta.y * scale;
    // Add Gyro fine-aim delta while Aim (LT) is held
    if (_gyroAimEnabled && state.left_trigger > 64 && _motionManager.deviceMotion) {
        CMRotationRate rr = _motionManager.deviceMotion.rotationRate;
        vx += -rr.y * 0.22;
        vy += rr.x * 0.22;
    }
    state.rx = (int16_t)lround(MAX(-1.0, MIN(1.0, vx)) * 32767.0);
    state.ry = (int16_t)lround(MAX(-1.0, MIN(1.0, vy)) * 32767.0);
    _lookX = state.rx;
    _lookY = state.ry;
    _lookDelta = CGPointZero;
    theft4_touch_store(state);

    // Bridge Xbox 360 vibration to CoreHaptics/UIImpactFeedbackGenerator (rate-limited 12 Hz)
    uint16_t leftMotor = 0, rightMotor = 0;
    if (_hapticsEnabled && theft4_touch_poll_rumble(&leftMotor, &rightMotor)) {
        if ((leftMotor > 6000 || rightMotor > 6000) && (now - _lastRumblePulse) >= 0.082) {
            _lastRumblePulse = now;
            if (leftMotor >= rightMotor) {
                [_heavyImpact impactOccurredWithIntensity:MIN(1.0, leftMotor / 65535.0)];
            } else {
                [_lightImpact impactOccurredWithIntensity:MIN(1.0, rightMotor / 65535.0)];
            }
        }
    }
}

- (void)dealloc {
    [_displayLink invalidate];
    [_motionManager stopDeviceMotionUpdates];
}

@end
