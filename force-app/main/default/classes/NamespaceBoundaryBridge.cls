/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * Package code cannot serialize, deserialize or construct a subscriber's public class. The class
 * ApexFluentlyNamespaceBoundaryBridge, deployed once by the subscriber, does it in their namespace.
 **/
public inherited sharing class NamespaceBoundaryBridge {
    public static final String BRIDGE_CLASS_NAME = 'ApexFluentlyNamespaceBoundaryBridge';

    private static Boolean lookedForTheBridge = false;

    @TestVisible
    private static Callable bridge {
        get {
            if (!lookedForTheBridge) {
                lookedForTheBridge = true;
                bridge = deployedBridge();
            }
            return bridge;
        }
        set {
            lookedForTheBridge = true;
            bridge = value;
        }
    }

    private static Callable deployedBridge() {
        if (String.isBlank(QueueableManager.API_PREFIX)) {
            return null;
        }
        Type bridgeType = Type.forName('', BRIDGE_CLASS_NAME);
        Boolean isUsable = bridgeType != null && Callable.class.isAssignableFrom(bridgeType);
        return isUsable ? (Callable) bridgeType.newInstance() : null;
    }

    public static Boolean reaches(String className) {
        return className != null && !isLibraryClass(className) && bridge != null;
    }

    private static Boolean isLibraryClass(String className) {
        return String.isNotBlank(QueueableManager.API_PREFIX) &&
            className.startsWith(QueueableManager.API_PREFIX);
    }

    public static Object deepCopy(Object value, String className) {
        return bridge.call(
            'deepCopy',
            new Map<String, Object>{ 'value' => value, 'className' => className }
        );
    }

    public static String serialize(Object value) {
        return (String) bridge.call('serialize', new Map<String, Object>{ 'value' => value });
    }

    public static Object deserialize(String payload, String className) {
        return bridge.call(
            'deserialize',
            new Map<String, Object>{ 'payload' => payload, 'className' => className }
        );
    }

    public static Object newInstanceOrNullWhenUnknown(String className) {
        try {
            return bridge.call('newInstance', new Map<String, Object>{ 'className' => className });
        } catch (NullPointerException unknownClass) {
            // The bridge runs Type.forName(className).newInstance(), so a name it cannot resolve
            // surfaces as this exception.
            return null;
        }
    }
}
