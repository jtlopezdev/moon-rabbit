# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Synthetic Xcode inputs. Keep these independent of the production readers."""


def debug_host(identifier):
    return {
        "TestHostBundleIdentifier": identifier,
        "TestHostPath": "__TESTROOT__/Debug/Moon Rabbit.app",
        "TestBundlePath": "__TESTHOST__/Contents/PlugIns/MoonRabbitTests.xctest",
        "EnvironmentVariables": {"MOON_RABBIT_TEST_HOST": "1"},
    }


def passed_arguments(values):
    return [{"nodeType": "Arguments", "name": value, "result": "Passed"} for value in values]


def enumeration(tests):
    return {"errors": [], "values": [{"enabledTests": [{"identifier": name} for name in tests]}]}


def ui_enumeration(tests):
    discovery = enumeration(tests)
    discovery["values"][0]["disabledTests"] = []
    return discovery


def identifiers(count):
    return [f"MoonRabbitUITests/NewSuite/testNew{index}()" for index in range(count)]


def report(*outcomes, bundle="MoonRabbitTests", kind="Unit test bundle", durations=None,
           arguments=None, nested=True):
    cases = []
    for identifier, outcome in outcomes:
        case = {"nodeType": "Test Case", "nodeIdentifier": identifier.split("/", 1)[1], "result": outcome}
        if durations and identifier in durations:
            case["durationInSeconds"] = durations[identifier]
        if arguments is not None:
            case["children"] = passed_arguments(arguments(identifier))
        cases.append(case)
    children = [{"nodeType": "Test Suite", "children": cases}] if nested else cases
    return {"testNodes": [{"nodeType": kind, "name": bundle, "children": children}]}
