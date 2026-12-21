// Copyright (c) Ning. ABI-checked Objective-C private message helpers.
#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <initializer_list>
#include <cstring>
#include <cstdlib>
#include <string>

namespace LF27ABI {

inline const char *stripQualifiers(const char *p) {
    while (p && *p && strchr("rnNoORV", *p)) ++p;
    return p ? p : "";
}

inline std::string normalizeStruct(const char *p) {
    p = stripQualifiers(p);
    std::string out;
    while (*p) {
        if (*p == '{') {
            out.push_back('{');
            ++p;
            while (*p && *p != '=' && *p != '}') ++p;
            if (*p == '=') { out.push_back('='); ++p; }
        } else if (*p == '"') {
            ++p;
            while (*p && *p != '"') ++p;
            if (*p == '"') ++p;
        } else {
            out.push_back(*p++);
        }
    }
    return out;
}

inline bool type(const char *actual, const char *expected) {
    if (!actual || !expected) return false;
    actual = stripQualifiers(actual);
    expected = stripQualifiers(expected);
    if (!strcmp(expected, "@?")) return actual[0] == '@';
    if (!strcmp(expected, "@")) return actual[0] == '@' && actual[1] != '?';
    if (!strcmp(expected, "B")) return !strcmp(actual, "B") || !strcmp(actual, "c");
    if (expected[0] == '{' && actual[0] == '{') return normalizeStruct(actual) == normalizeStruct(expected);
    return strcmp(actual, expected) == 0;
}

inline bool method(Class cls, SEL sel, const char *ret, std::initializer_list<const char *> args) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : nullptr;
    if (!m || method_getNumberOfArguments(m) != args.size() + 2) return false;
    char *t = method_copyReturnType(m);
    bool ok = type(t, ret);
    free(t);
    unsigned i = 2;
    for (const char *arg : args) {
        t = method_copyArgumentType(m, i++);
        ok = ok && type(t, arg);
        free(t);
    }
    return ok;
}

inline bool object(id obj, const char *sel, const char *ret, std::initializer_list<const char *> args = {}) {
    return obj && method(object_getClass(obj), sel_registerName(sel), ret, args);
}

inline bool protocolMethod(Protocol *protocol, const char *name, const char *ret, std::initializer_list<const char *> args = {}) {
    if (!protocol) return false;
    SEL sel = sel_registerName(name);
    objc_method_description d = protocol_getMethodDescription(protocol, sel, NO, YES);
    if (!d.types) d = protocol_getMethodDescription(protocol, sel, YES, YES);
    if (!d.types) return false;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:d.types];
    if (!s || s.numberOfArguments != args.size() + 2 || !type(s.methodReturnType, ret)) return false;
    unsigned i = 2;
    for (const char *arg : args)
        if (!type([s getArgumentTypeAtIndex:i++], arg)) return false;
    return true;
}

inline id get(id obj, const char *sel) {
    return object(obj, sel, "@") ? ((id(*)(id, SEL))objc_msgSend)(obj, sel_registerName(sel)) : nil;
}

inline bool boolean(id obj, const char *sel) {
    return object(obj, sel, "B") && ((bool(*)(id, SEL))objc_msgSend)(obj, sel_registerName(sel));
}

inline void set(id obj, const char *sel, id value) {
    if (object(obj, sel, "v", {"@"})) ((void(*)(id, SEL, id))objc_msgSend)(obj, sel_registerName(sel), value);
}

inline long long integer(id obj, const char *sel, long long fallback = 0) {
    return object(obj, sel, "q") ? ((long long(*)(id, SEL))objc_msgSend)(obj, sel_registerName(sel)) : fallback;
}

inline void setInteger(id obj, const char *sel, long long value) {
    if (object(obj, sel, "v", {"q"})) ((void(*)(id, SEL, long long))objc_msgSend)(obj, sel_registerName(sel), value);
}

inline void invalidate(id token, NSString *reason) { set(token, "invalidateWithReason:", reason); }

inline id ivarObject(id obj, const char *name) {
    if (!obj) return nil;
    Ivar v = class_getInstanceVariable(object_getClass(obj), name);
    const char *t = v ? ivar_getTypeEncoding(v) : nullptr;
    return t && t[0] == '@' ? object_getIvar(obj, v) : nil;
}

}
