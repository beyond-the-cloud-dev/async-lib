/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * Returns null when the name does not resolve, and throws when it resolves but cannot be
 * constructed. Callers need those apart, because the first means "not reachable from here" and the
 * second means "no usable constructor", and only they know which setting to name in the message.
 **/
public inherited sharing class GlobalClassFactory {
    private static Map<String, Object> instanceByClassName = new Map<String, Object>();

    public static Object newInstance(String className) {
        if (String.isBlank(className)) {
            return null;
        }
        if (!instanceByClassName.containsKey(className)) {
            instanceByClassName.put(className, constructOrRememberFailure(className));
        }
        return instanceByClassName.get(className);
    }

    private static Object constructOrRememberFailure(String className) {
        try {
            Type resolved = Type.forName(className);
            if (resolved != null) {
                return resolved.newInstance();
            }
            return NamespaceBoundaryBridge.reaches(className)
                ? NamespaceBoundaryBridge.newInstanceOrNullWhenUnknown(className)
                : null;
        } catch (Exception constructorFailure) {
            instanceByClassName.put(className, null);
            throw constructorFailure;
        }
    }
}
