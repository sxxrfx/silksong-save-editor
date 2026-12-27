// Loaded into the copies that drive.py starts, in place of what belongs to the user or what macOS shows in a process of its own.
// Everything else is the shipped code.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static NSString *box(NSString *name) { return [[NSProcessInfo.processInfo.environment[@"STANDIN"] stringByAppendingPathComponent:name] copy]; }

static void say(NSString *line) {
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:box(@"asked")];
    [file seekToEndOfFile];
    [file writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
}

static void replace(Class class, SEL name, id block) { method_setImplementation(class_getInstanceMethod(class, name), imp_implementationWithBlock(block)); }

static NSString *text(id value) { return [value isKindOfClass:NSString.class] ? value : [value respondsToSelector:@selector(stringValue)] ? [value stringValue] : @""; }

static void walk(id one, NSWindow *window, NSMutableArray *all, NSPointerArray *still, int depth) {
    [still addPointer:(__bridge void *)one];
    NSRect frame = [one accessibilityFrame];
    id hit = [window accessibilityHitTest:NSMakePoint(NSMidX(frame), NSMidY(frame))];
    [all addObject:[NSMutableDictionary dictionaryWithDictionary:@{@"role": [one accessibilityRole] ?: @"", @"label": [one accessibilityLabel] ?: @"", @"value": text([one accessibilityValue]), @"enabled": @([one isAccessibilityEnabled]),
                     @"depth": @(depth), @"modal": @([one isAccessibilityModal]), @"width": @(frame.size.width), @"hit": hit ? [hit accessibilityLabel] ?: @"" : @"nothing"}]];
    for (id child in NSAccessibilityUnignoredChildren([one accessibilityChildren] ?: @[])) walk(child, window, all, still, depth + 1);
}

@interface Held : NSObject
@property NSPasteboard *draggingPasteboard;
@end
@implementation Held
@end

static void drop(void) {
    Held *held = Held.new;
    held.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    [held.draggingPasteboard writeObjects:@[[NSURL fileURLWithPath:[NSString stringWithContentsOfFile:box(@"drop") encoding:NSUTF8StringEncoding error:nil]]]];
    for (NSWindow *window in NSApp.windows) {
        NSView *view = window.contentView;
        if (![view.registeredDraggedTypes containsObject:NSPasteboardTypeFileURL]) continue;
        BOOL taken = [view draggingEntered:(id)held] == NSDragOperationCopy && [view performDragOperation:(id)held];
        [view draggingEnded:(id)held];
        say(taken ? @"The window took the file" : @"The window refused the file");
    }
    [held.draggingPasteboard releaseGlobally];
}

static void on(int number, dispatch_block_t work) {
    static dispatch_source_t sources[32];
    signal(number, SIG_IGN);
    sources[number] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, number, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(sources[number], work);
    dispatch_resume(sources[number]);
}

// With HURRY, what the app does later comes ten times sooner.
static void sooner(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t job) {
    dispatch_time_t now = dispatch_time(DISPATCH_TIME_NOW, 0);
    dispatch_after(getenv("HURRY") && when > now ? now + (when - now) / 10 : when, queue, job);
}
__attribute__((used, section("__DATA,__interpose"))) static const struct { void *ours, *theirs; } later = { (void *)sooner, (void *)dispatch_after };

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        [NSData.data writeToFile:box(@"asked") atomically:NO];
        NSPasteboard *board = [NSPasteboard pasteboardWithName:NSProcessInfo.processInfo.environment[@"STANDIN_BOARD"]];
        replace(object_getClass(NSPasteboard.class), @selector(generalPasteboard), ^(id me) { return board; });
        replace(NSWorkspace.class, @selector(selectFile:inFileViewerRootedAtPath:), ^BOOL(id me, NSString *path, NSString *root) { say([@"Finder shows " stringByAppendingString:path]); return YES; });
        replace(NSOpenPanel.class, @selector(URL), ^(id me) { return [NSURL fileURLWithPath:[NSString stringWithContentsOfFile:box(@"choose") encoding:NSUTF8StringEncoding error:nil] ?: @"/"]; });
        replace(NSSavePanel.class, @selector(beginSheetModalForWindow:completionHandler:), ^(NSOpenPanel *me, NSWindow *window, void (^then)(NSModalResponse)) {
            say([NSString stringWithFormat:@"Choose a %@: %@", me.canChooseDirectories ? @"folder" : @"file", me.message]);
            BOOL chosen = [NSFileManager.defaultManager fileExistsAtPath:box(@"choose")];
            dispatch_async(dispatch_get_main_queue(), ^{ then(chosen ? NSModalResponseOK : NSModalResponseCancel); });
        });
        on(SIGUSR1, ^{ drop(); });
        on(SIGUSR2, ^{
            NSMutableArray *all = NSMutableArray.array;
            // VoiceOver is another program. It asks about an element long after it got the list, so the element has to be there still.
            NSPointerArray *still = NSPointerArray.weakObjectsPointerArray;
            @autoreleasepool {
                for (NSWindow *window in NSApp.windows) if (window.contentView.subviews.count > 3) for (id one in NSAccessibilityUnignoredChildren(@[window.contentView])) walk(one, window, all, still, 0);
            }
            for (NSUInteger i = 0; i < all.count; i++) all[i][@"stays"] = @([still pointerAtIndex:i] != NULL);
            [[NSJSONSerialization dataWithJSONObject:all options:0 error:nil] writeToFile:box(@"voiceover") atomically:YES];
        });
    }
}
