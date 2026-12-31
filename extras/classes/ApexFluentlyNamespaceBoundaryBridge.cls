/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * Shared by Async Lib, SOQL Lib and Apex Fluently. The source of truth is the Apex Fluently
 * repository: keep the class below identical to it, and do not rename it.
 **/
global with sharing class ApexFluentlyNamespaceBoundaryBridge implements Callable {
    global Object call(String action, Map<String, Object> args) {
        switch on action {
            when 'describe' {
                return new Map<String, Object>{
                    'version' => '1.0.0',
                    'actions' => new List<String>{
                        'describe',
                        'query',
                        'serialize',
                        'deserialize',
                        'deepCopy',
                        'newInstance'
                    }
                };
            }
            when 'query' {
                return args.get('withoutSharing') == true
                    ? new WithoutSharingReader().rows(args)
                    : new WithSharingReader().rows(args);
            }
            when 'serialize' {
                return JSON.serialize(args.get('value'));
            }
            when 'deserialize' {
                Type target = Type.forName((String) args.get('className'));
                return target == null
                    ? null
                    : JSON.deserialize((String) args.get('payload'), target);
            }
            when 'deepCopy' {
                return JSON.deserialize(
                    JSON.serialize(args.get('value')),
                    Type.forName((String) args.get('className'))
                );
            }
            when 'newInstance' {
                return Type.forName((String) args.get('className'))?.newInstance();
            }
        }
        throw new IllegalArgumentException(
            'ApexFluentlyNamespaceBoundaryBridge does not know action "' + action + '"'
        );
    }

    private static AccessLevel accessLevelOf(Map<String, Object> args) {
        return args.get('systemMode') == true ? AccessLevel.SYSTEM_MODE : AccessLevel.USER_MODE;
    }

    private static Map<String, Object> bindsOf(Map<String, Object> args) {
        return (Map<String, Object>) args.get('binds') ?? new Map<String, Object>();
    }

    private with sharing class WithSharingReader {
        private List<SObject> rows(Map<String, Object> args) {
            return Database.queryWithBinds(
                (String) args.get('soql'),
                bindsOf(args),
                accessLevelOf(args)
            );
        }
    }

    private without sharing class WithoutSharingReader {
        private List<SObject> rows(Map<String, Object> args) {
            return Database.queryWithBinds(
                (String) args.get('soql'),
                bindsOf(args),
                accessLevelOf(args)
            );
        }
    }
}
