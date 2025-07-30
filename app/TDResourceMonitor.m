#import "TDResourceMonitor.h"
#import "TDHelperClient.h"
#import "TDLocalization.h"
#import "TDModels.h"
#import <mach/mach_time.h>
#import <sys/resource.h>
#import <unistd.h>

extern int proc_pid_rusage(int pid, int flavor, rusage_info_t *buffer);

static uint64_t TDMachTicksToNs(uint64_t ticks) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (tb.denom > 0) ? (ticks * (uint64_t)tb.numer / (uint64_t)tb.denom) : ticks;
}

@interface TDResourceMonitor ()
@property (nonatomic, assign) unsigned long long tailscaledMemBytes;
@property (nonatomic, assign) unsigned long long guardMemBytes;
@property (nonatomic, assign) unsigned long long appMemBytes;
@property (nonatomic, assign) double tsCpuPct;
@property (nonatomic, assign) double guardCpuPct;
@property (nonatomic, assign) double appCpuPct;
@property (nonatomic, assign) BOOL hasCpuSample;
@property (nonatomic, assign) unsigned long long prevSampleNs;
@property (nonatomic, assign) unsigned long long prevTsCpuNs;
@property (nonatomic, assign) unsigned long long prevGuardCpuNs;
@property (nonatomic, assign) unsigned long long prevAppCpuNs;
@end

@implementation TDResourceMonitor

- (void)updateWithDaemonInfo:(TDDaemonInfo *)info {
    self.tailscaledMemBytes = info.tailscaledMemBytes;
    self.guardMemBytes = info.guardMemBytes;

    unsigned long long appCpuNs = 0;
    struct rusage_info_v2 ri;
    memset(&ri, 0, sizeof(ri));
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V2, (rusage_info_t *)&ri) == 0) {
        self.appMemBytes = ri.ri_phys_footprint;
        appCpuNs = TDMachTicksToNs(ri.ri_user_time + ri.ri_system_time);
    }

    unsigned long long nowNs = info.sampleNs > 0 ? info.sampleNs : TDMachTicksToNs(mach_absolute_time());
    if (self.prevSampleNs > 0 && nowNs > self.prevSampleNs) {
        double dt = (double)(nowNs - self.prevSampleNs);
        self.tsCpuPct = (info.tailscaledCpuNs >= self.prevTsCpuNs)
            ? (100.0 * (double)(info.tailscaledCpuNs - self.prevTsCpuNs) / dt) : 0.0;
        self.guardCpuPct = (info.guardCpuNs >= self.prevGuardCpuNs)
            ? (100.0 * (double)(info.guardCpuNs - self.prevGuardCpuNs) / dt) : 0.0;
        self.appCpuPct = (appCpuNs >= self.prevAppCpuNs)
            ? (100.0 * (double)(appCpuNs - self.prevAppCpuNs) / dt) : 0.0;
        self.hasCpuSample = YES;
    }
    self.prevSampleNs = nowNs;
    self.prevTsCpuNs = info.tailscaledCpuNs;
    self.prevGuardCpuNs = info.guardCpuNs;
    self.prevAppCpuNs = appCpuNs;
}

@end

@interface TDResourceRowView : UIView
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *cpuLabel;
@property (nonatomic, strong) UILabel *memLabel;
- (void)configureWithName:(NSString *)name
                   cpuPct:(double)cpuPct
                   hasCpu:(BOOL)hasCpu
                 memBytes:(unsigned long long)memBytes
                   active:(BOOL)active;
@end

@implementation TDResourceRowView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.nameLabel = [UILabel new];
    self.nameLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.cpuLabel = [UILabel new];
    self.cpuLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.cpuLabel.textColor = [UIColor secondaryLabelColor];
    self.cpuLabel.textAlignment = NSTextAlignmentRight;
    self.cpuLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.memLabel = [UILabel new];
    self.memLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    self.memLabel.textAlignment = NSTextAlignmentRight;
    self.memLabel.translatesAutoresizingMaskIntoConstraints = NO;

    [self addSubview:self.nameLabel];
    [self addSubview:self.cpuLabel];
    [self addSubview:self.memLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.nameLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [self.memLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.memLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [self.memLabel.widthAnchor constraintEqualToConstant:72],
        [self.cpuLabel.trailingAnchor constraintEqualToAnchor:self.memLabel.leadingAnchor constant:-12],
        [self.cpuLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [self.cpuLabel.widthAnchor constraintEqualToConstant:52],
        [self.nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.cpuLabel.leadingAnchor constant:-8],
        [self.heightAnchor constraintEqualToConstant:21],
    ]];
    return self;
}

- (void)configureWithName:(NSString *)name
                   cpuPct:(double)cpuPct
                   hasCpu:(BOOL)hasCpu
                 memBytes:(unsigned long long)memBytes
                   active:(BOOL)active {
    self.nameLabel.text = name;
    self.nameLabel.textColor = active ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    if (!active) self.cpuLabel.text = @"—";
    else if (!hasCpu) self.cpuLabel.text = @"…";
    else self.cpuLabel.text = [NSString stringWithFormat:@"%.1f%%", cpuPct];
    self.memLabel.text = (active && memBytes > 0) ? [TDFormatters formatBytes:(long long)memBytes] : @"—";
    self.memLabel.textColor = active ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
}

@end

@interface TDResourceMonitorCell ()
@property (nonatomic, strong) UILabel *procHeader;
@property (nonatomic, strong) UILabel *memHeader;
@property (nonatomic, strong) TDResourceRowView *tsRow;
@property (nonatomic, strong) TDResourceRowView *guardRow;
@property (nonatomic, strong) TDResourceRowView *appRow;
@end

@implementation TDResourceMonitorCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    [self setupViews];
    return self;
}

- (void)setupViews {
    UIView *cv = self.contentView;

    self.procHeader = [UILabel new];
    self.procHeader.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    self.procHeader.textColor = [UIColor secondaryLabelColor];
    self.procHeader.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *hCpu = [UILabel new];
    hCpu.text = @"CPU";
    hCpu.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    hCpu.textColor = [UIColor secondaryLabelColor];
    hCpu.textAlignment = NSTextAlignmentRight;
    hCpu.translatesAutoresizingMaskIntoConstraints = NO;

    self.memHeader = [UILabel new];
    self.memHeader.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    self.memHeader.textColor = [UIColor secondaryLabelColor];
    self.memHeader.textAlignment = NSTextAlignmentRight;
    self.memHeader.translatesAutoresizingMaskIntoConstraints = NO;

    [cv addSubview:self.procHeader];
    [cv addSubview:hCpu];
    [cv addSubview:self.memHeader];

    UIView *sep = [UIView new];
    sep.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.35];
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:sep];

    self.tsRow = [TDResourceRowView new];
    self.guardRow = [TDResourceRowView new];
    self.appRow = [TDResourceRowView new];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.tsRow, self.guardRow, self.appRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [self.procHeader.topAnchor constraintEqualToAnchor:cv.topAnchor constant:10],
        [self.procHeader.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [self.memHeader.centerYAnchor constraintEqualToAnchor:self.procHeader.centerYAnchor],
        [self.memHeader.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [self.memHeader.widthAnchor constraintEqualToConstant:72],
        [hCpu.centerYAnchor constraintEqualToAnchor:self.procHeader.centerYAnchor],
        [hCpu.trailingAnchor constraintEqualToAnchor:self.memHeader.leadingAnchor constant:-12],
        [hCpu.widthAnchor constraintEqualToConstant:52],
        [sep.topAnchor constraintEqualToAnchor:self.procHeader.bottomAnchor constant:6],
        [sep.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [sep.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [sep.heightAnchor constraintEqualToConstant:0.5],
        [stack.topAnchor constraintEqualToAnchor:sep.bottomAnchor constant:7],
        [stack.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-10],
    ]];
}

- (void)configureWithMonitor:(TDResourceMonitor *)monitor {
    self.procHeader.text = TDLoc(@"field.proc_col");
    self.memHeader.text = TDLoc(@"field.mem_col");
    [self.tsRow configureWithName:@"tailscaled"
                           cpuPct:monitor.tsCpuPct
                           hasCpu:monitor.hasCpuSample
                         memBytes:monitor.tailscaledMemBytes
                           active:(monitor.tailscaledMemBytes > 0)];
    [self.guardRow configureWithName:TDLoc(@"field.route_guard_short")
                              cpuPct:monitor.guardCpuPct
                              hasCpu:monitor.hasCpuSample
                            memBytes:monitor.guardMemBytes
                              active:(monitor.guardMemBytes > 0)];
    [self.appRow configureWithName:@"TailDesk App"
                            cpuPct:monitor.appCpuPct
                            hasCpu:monitor.hasCpuSample
                          memBytes:monitor.appMemBytes
                            active:(monitor.appMemBytes > 0)];
}

@end
