//
//  InstanceMethodInterceptorTests.swift
//  ChouTi
//
//  Created by Honghao Zhang on 2/1/26.
//  Copyright © 2020 Honghao Zhang.
//
//  MIT License
//
//  Copyright (c) 2020 Honghao Zhang (github.com/honghaoz)
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to
//  deal in the Software without restriction, including without limitation the
//  rights to use, copy, modify, merge, publish, distribute, sublicense, and/or
//  sell copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS
//  IN THE SOFTWARE.
//

import Foundation
import ObjectiveC

import ChouTiTest
import XCTest

@testable import ChouTi

class InstanceMethodInterceptorTests: XCTestCase {

  @objc(ChouTiIMI_PrefixedTestObject)
  final class PrefixedTestObject: NSObject {

    @objc dynamic func foo() {}
  }

  class TestObject: NSObject {

    private let lock = NSLock()

    @objc dynamic var value: Int = 0

    private(set) var fooCallCount = 0
    private(set) var barCallCount = 0
    private(set) var argCallCount = 0
    private(set) var returnCallCount = 0

    var fooClosure: (() -> Void)?

    @objc dynamic func foo() {
      lock.lock()
      fooCallCount += 1
      lock.unlock()
      fooClosure?()
    }

    @objc dynamic func bar() {
      lock.lock()
      barCallCount += 1
      lock.unlock()
    }

    @objc dynamic func withArg(_ value: Int) {
      lock.lock()
      argCallCount += 1
      lock.unlock()
    }

    @objc dynamic func returnsInt() -> Int {
      lock.lock()
      returnCallCount += 1
      lock.unlock()
      return 42
    }
  }

  final class TestObjectSubclass: TestObject {

    private(set) var subclassFooCallCount = 0

    @objc override dynamic func foo() {
      subclassFooCallCount += 1
      super.foo()
    }
  }

  final class TestObjectNoSuperSubclass: TestObject {

    private(set) var subclassFooCallCount = 0

    @objc override dynamic func foo() {
      subclassFooCallCount += 1
    }
  }

  final class TestObjectSelectorSubclass: TestObject {

    private(set) var bazCallCount = 0

    @objc dynamic func baz() {
      bazCallCount += 1
    }
  }

  final class AnotherTestObjectSubclass: TestObject {

    private(set) var subclassFooCallCount = 0

    @objc override dynamic func foo() {
      subclassFooCallCount += 1
      super.foo()
    }
  }

  class ResolvingTestObject: NSObject {
    static var resolvedSelectors: [Selector] = []

    override class func resolveInstanceMethod(_ selector: Selector!) -> Bool {
      resolvedSelectors.append(selector)
      return super.resolveInstanceMethod(selector)
    }
  }

  final class ResolvingTestObjectSubclass: ResolvingTestObject {
    @objc dynamic var value = 0
    @objc dynamic func foo() {}
  }

  // MARK: - Non-KVO

  func test_singleSelector_singleHook() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { theObject, selector, callOriginal in
      expect(theObject) === object
      expect(selector) == #selector(TestObject.foo)
      hookCount += 1
      callOriginal()
    }

    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when call the method
    object.foo()

    // then the hook should be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when cancel the token
    token.cancel()

    // then the class should be the original class
    expect(getClassName(object)) == originalClassName

    // when call the method again
    object.foo()

    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2
  }

  func test_singleSelector_singleHook_executionOrder_originalFirst() {
    // given a non-KVO object
    let object = TestObject()

    var order: [Int] = []
    object.fooClosure = {
      order.append(1)
    }

    // when intercept the method
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      callOriginal() // call original first
      order.append(2)
    }

    // when call the method
    object.foo()

    // then the original should be called first
    expect(order) == [1, 2]
  }

  func test_singleSelector_singleHook_executionOrder_originalLast() {
    // given a non-KVO object
    let object = TestObject()

    var order: [Int] = []
    object.fooClosure = {
      order.append(1)
    }

    // when intercept the method
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal() // call original last
    }

    // when call the method
    object.foo()

    // then the original should be called last
    expect(order) == [2, 1]
  }

  func test_singleSelector_multipleHooks_executionOrder() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    var order: [Int] = []
    object.fooClosure = {
      order.append(0)
    }

    // when intercept the method with multiple hooks
    let token1 = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(1)
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should be the dynamic subclass

    let token2 = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // no nested subclassing

    let token3 = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(3)
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // no nested subclassing

    // when call the method
    object.foo()

    // then the hooks should be called in the order of the interceptors
    expect(order) == [1, 0, 2, 3]
    expect(object.fooCallCount) == 1 // the original should be called once

    // when cancel the tokens
    token1.cancel()
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should not revert as there are still hooks registered

    token2.cancel()
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should not revert as there are still hooks registered

    token3.cancel()
    expect(getClassName(object)) == originalClassName // the class should revert to the original class
  }

  func test_singleSelector_multipleHooks_executionOrder_originalInMiddle() {
    // given a non-KVO object
    let object = TestObject()

    var order: [Int] = []
    object.fooClosure = {
      order.append(0)
    }

    // when intercept the method with multiple hooks
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(1)
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal() // call original in middle
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(3)
    }

    // when call the method
    object.foo()

    // then the hooks should be called in the order of the interceptors
    expect(order) == [1, 2, 0, 3] // the original method should be called in the middle
    expect(object.fooCallCount) == 1
  }

  func test_multipleSelectors() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the methods
    var fooHooks = 0
    let fooToken = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      fooHooks += 1
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should be the dynamic subclass

    // when intercept the other method
    var barHooks = 0
    let barToken = object.intercept(selector: #selector(TestObject.bar)) { _, _, callOriginal in
      barHooks += 1
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should be the same as the previous one

    // when call the methods
    object.foo()
    expect(fooHooks) == 1
    expect(barHooks) == 0
    expect(object.fooCallCount) == 1
    expect(object.barCallCount) == 0

    object.bar()
    expect(fooHooks) == 1
    expect(barHooks) == 1
    expect(object.fooCallCount) == 1
    expect(object.barCallCount) == 1

    // when cancel the tokens
    fooToken.cancel()
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)" // the class should not revert as there are still hooks registered
    barToken.cancel()
    expect(getClassName(object)) == originalClassName // the class should revert to the original class
  }

  func test_selectorWithArguments_isIgnored() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    var hookCount = 0
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    // when intercept the method with arguments
    object.intercept(selector: #selector(TestObject.withArg(_:))) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "intercept only supports void methods with no args"
    expect(getClassName(object)) == originalClassName

    // when call the method with arguments
    object.withArg(2)

    // then the hook should not be called
    expect(hookCount) == 0
    expect(object.argCallCount) == 1
  }

  func test_selectorWithExistingSingleArgHook_isIgnored() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // seed a single-arg hook for the same selector
    let state = InstanceMethodInterceptor.state(for: object)
    var hooks = InstanceMethodInterceptor.HookBlocksWithArg()
    let token = ValueCancellableToken(value: { _, _, _, _ in } as InstanceMethodInterceptor.InstanceMethodInvokeBlockWithArgAny) { _ in }
    token.store(in: &hooks)
    state.hookBlocksBySelectorWithArg[#selector(TestObject.foo)] = hooks

    var hookCount = 0
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    // when intercept the method with a no-arg hook
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "intercept only supports one signature per selector; existing hook with arguments found"
    expect(getClassName(object)) == originalClassName

    // when call the method
    object.foo()

    // then the hook should not be called
    expect(hookCount) == 0
    expect(object.fooCallCount) == 1
  }

  func test_selectorWithSingleArgument_isIntercepted() {
    let object = TestObject()
    let originalClassName = getClassName(object)

    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.withArg(_:))) { (_, _, value: Int, callOriginal) in
      hookCount += 1
      callOriginal(value)
    }

    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    object.withArg(2)
    expect(hookCount) == 1
    expect(object.argCallCount) == 1

    token.cancel()
    expect(getClassName(object)) == originalClassName
  }

  func test_selectorWithReturnValue_isIgnored() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    var hookCount = 0
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    // when intercept the method with a return value
    object.intercept(selector: #selector(TestObject.returnsInt)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "intercept only supports void methods with no args"
    expect(getClassName(object)) == originalClassName

    // when call the method
    _ = object.returnsInt()

    // then the hook should not be called
    expect(hookCount) == 0
    expect(object.returnCallCount) == 1
  }

  func test_selectorNotFound_isIgnored() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)
    let selector = NSSelectorFromString("nonexistentSelector")

    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    // when intercept a selector that does not exist
    object.intercept(selector: selector) { _, _, callOriginal in
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "Failed to find method for selector"
    expect(getClassName(object)) == originalClassName
  }

  func test_intercept_cancel_without_invoke() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the method but never invoke it
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when cancel the token
    token.cancel()

    // then the class should be the original class
    expect(getClassName(object)) == originalClassName

    // when call the method
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 0
    expect(object.fooCallCount) == 1
  }

  func test_cancel_after_state_removed_isIgnored() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the method
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      callOriginal()
    }

    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when remove associated state before cancelling
    objc_removeAssociatedObjects(object)

    // then cancelling should be ignored and not crash
    token.cancel()
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"
  }

  func test_invokeHooks_without_state_calls_original() {
    // given a non-KVO object
    let object = TestObject()

    // when intercept the method
    var hookCount = 0
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // remove associated state so invokeHooks sees no state
    objc_removeAssociatedObjects(object)

    // when call the method
    object.foo()

    // then original should be called and hooks should not run
    expect(hookCount) == 0
    expect(object.fooCallCount) == 1
  }

  func test_invokeHooks_without_state_on_swizzled_subclass_calls_original() {
    // given a swizzled subclass created by another instance
    let object = TestObject()
    let subclassToken = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      callOriginal()
    }
    let subclassName = getClassName(object)
    guard let subclass = NSClassFromString(subclassName) else {
      fail("Failed to find subclass for swizzled class")
      return
    }

    // when another instance is forced onto the subclass without state
    let otherObject = TestObject()
    object_setClass(otherObject, subclass)

    // then calling the method should invoke the original via the no-state path
    otherObject.foo()
    expect(otherObject.fooCallCount) == 1

    // cleanup
    subclassToken.cancel()
  }

  func test_invokeHooks_reentrancy_calls_original_directly() {
    // given a non-KVO object
    let object = TestObject()

    // when intercept the method and re-enter the same selector
    var hookCount = 0
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      object.foo()
      callOriginal()
    }

    // when call the method
    object.foo()

    // then the hook should run once and original should be called twice
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2
  }

  func test_concurrent_invocations_should_invoke_hooks_for_each_call() {
    // This test demonstrates a concurrency bug: the global reentrancy guard
    // causes hooks to be skipped for concurrent invocations on the same selector.
    let object = TestObject()

    // Semaphores to pause hooks so the second call overlaps.
    let hookEnteredFirst = DispatchSemaphore(value: 0)
    let hookEnteredSecond = DispatchSemaphore(value: 0)
    let hookRelease = DispatchSemaphore(value: 0)

    // Track completion of both async calls.
    let group = DispatchGroup()

    // Thread-safe hook counter.
    let lock = NSLock()
    var hookCount = 0

    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      lock.lock()
      hookCount += 1
      let currentCount = hookCount
      lock.unlock()

      // Signal that each hook started, then block it.
      if currentCount == 1 {
        hookEnteredFirst.signal()
      } else if currentCount == 2 {
        hookEnteredSecond.signal()
      }
      _ = hookRelease.wait(timeout: .now() + 2)

      callOriginal()
    }

    // First call: enters the hook and blocks.
    group.enter()
    DispatchQueue.global(qos: .default).async {
      object.foo()
      group.leave()
    }

    // Wait until the first hook is running so the next call overlaps.
    if hookEnteredFirst.wait(timeout: .now() + 2) == .timedOut {
      // Release in case a hook is blocked.
      hookRelease.signal()
      hookRelease.signal()
      token.cancel()
      fail("Timed out waiting for first hook to start")
      return
    }

    // Second call: should also run hooks even while the first is in progress.
    group.enter()
    DispatchQueue.global(qos: .default).async {
      object.foo()
      group.leave()
    }

    if hookEnteredSecond.wait(timeout: .now() + 2) == .timedOut {
      // Release in case a hook is blocked.
      hookRelease.signal()
      hookRelease.signal()
      token.cancel()
      fail("Timed out waiting for second hook to start")
      return
    }

    // Unblock both hooks and wait for both calls to finish.
    hookRelease.signal()
    hookRelease.signal()

    if group.wait(timeout: .now() + 2) == .timedOut {
      // Release in case any hook is blocked.
      hookRelease.signal()
      hookRelease.signal()
      token.cancel()
      fail("Timed out waiting for concurrent calls to finish")
      return
    }

    // Expected: both calls should invoke hooks and originals.
    expect(object.fooCallCount) == 2
    expect(hookCount) == 2
    token.cancel()
  }

  func test_intercept_on_prefixed_class_asserts_missing_method() {
    // given an object whose class name already has the interceptor prefix
    let object = PrefixedTestObject()
    let originalClassName = getClassName(object)

    // when intercept the method
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    var hookCount = 0
    let token = object.intercept(selector: #selector(PrefixedTestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "Failed to find method for selector"

    // and the class should remain the same (no nested subclass)
    expect(getClassName(object)) == originalClassName

    // when call the method
    object.foo()
    expect(hookCount) == 0

    // when cancel the token
    token.cancel()
    expect(getClassName(object)) == originalClassName
  }

  func test_intercept_on_base_and_subclass_instances() {
    // given a base instance with an interception
    let baseObject = TestObject()
    let baseClassName = getClassName(baseObject)

    var baseHookCount = 0
    let baseToken = baseObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      baseHookCount += 1
      callOriginal()
    }
    expect(getClassName(baseObject)) == "ChouTiIMI_\(baseClassName)"

    // when a subclass instance intercepts the same selector
    let subclassObject = TestObjectSubclass()
    let subclassClassName = getClassName(subclassObject)

    var subclassHookCount = 0
    let subclassToken = subclassObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      subclassHookCount += 1
      callOriginal()
    }
    expect(getClassName(subclassObject)) == "ChouTiIMI_\(subclassClassName)"

    // then each instance should invoke its own hook and original once per call
    baseObject.foo()
    expect(baseHookCount) == 1
    expect(baseObject.fooCallCount) == 1

    subclassObject.foo()
    expect(subclassHookCount) == 1
    expect(subclassObject.fooCallCount) == 1
    expect(subclassObject.subclassFooCallCount) == 1

    // cancelling one interception should not affect the other
    baseToken.cancel()
    expect(getClassName(baseObject)) == baseClassName
    expect(getClassName(subclassObject)) == "ChouTiIMI_\(subclassClassName)"

    subclassToken.cancel()
    expect(getClassName(subclassObject)) == subclassClassName
  }

  func test_intercept_on_subclass_without_calling_super() {
    // given a subclass that does not call super
    let object = TestObjectNoSuperSubclass()
    let originalClassName = getClassName(object)

    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when calling the method
    object.foo()

    // then the hook and subclass implementation should be invoked
    expect(hookCount) == 1
    expect(object.subclassFooCallCount) == 1
    expect(object.fooCallCount) == 0

    // cleanup
    token.cancel()
    expect(getClassName(object)) == originalClassName
  }

  func test_intercept_selector_defined_only_on_subclass() {
    // given a subclass that defines its own selector
    let object = TestObjectSelectorSubclass()
    let originalClassName = getClassName(object)

    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObjectSelectorSubclass.baz)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when calling the subclass-only selector
    object.baz()

    // then the hook and original should run
    expect(hookCount) == 1
    expect(object.bazCallCount) == 1

    // cleanup
    token.cancel()
    expect(getClassName(object)) == originalClassName
  }

  func test_intercept_on_multiple_subclasses() {
    // given two different subclasses
    let object1 = TestObjectSubclass()
    let object2 = AnotherTestObjectSubclass()
    let className1 = getClassName(object1)
    let className2 = getClassName(object2)

    var hookCount1 = 0
    let token1 = object1.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount1 += 1
      callOriginal()
    }
    expect(getClassName(object1)) == "ChouTiIMI_\(className1)"

    var hookCount2 = 0
    let token2 = object2.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount2 += 1
      callOriginal()
    }
    expect(getClassName(object2)) == "ChouTiIMI_\(className2)"
    expect(getClassName(object1)) != getClassName(object2)

    // when calling the method on each instance
    object1.foo()
    object2.foo()

    // then hooks and originals should be called for each instance
    expect(hookCount1) == 1
    expect(object1.subclassFooCallCount) == 1
    expect(object1.fooCallCount) == 1

    expect(hookCount2) == 1
    expect(object2.subclassFooCallCount) == 1
    expect(object2.fooCallCount) == 1

    // cleanup
    token1.cancel()
    token2.cancel()
    expect(getClassName(object1)) == className1
    expect(getClassName(object2)) == className2
  }

  // MARK: - KVO

  func test_KVO_singleSelector_singleHook_KVO_intercept_unintercept_unKVO() {
    // given a KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should be still the KVO class
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method
    object.foo()
    // then the hook should be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when cancel the interception
    token.cancel()
    // then the class should be still the KVO class
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2

    // when invalidate KVO observation
    observation.invalidate()
    // then the class should be the original class
    expect(getClassName(object)) == originalClassName
  }

  func test_KVO_singleSelector_singleHook_executionOrder_originalFirst() {
    // given a KVO object
    let object = TestObject()

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    var order: [Int] = []
    object.fooClosure = {
      order.append(1)
    }

    // when intercept the method
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      callOriginal() // call original first
      order.append(2)
    }

    // when call the method
    object.foo()
    // then the original should be called first
    expect(order) == [1, 2]
  }

  func test_KVO_singleSelector_singleHook_executionOrder_originalLast() {
    // given a KVO object
    let object = TestObject()

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    var order: [Int] = []
    object.fooClosure = {
      order.append(1)
    }

    // when intercept the method
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal() // call original last
    }

    // when call the method
    object.foo()
    // then the original should be called last
    expect(order) == [2, 1]
  }

  func test_KVO_singleSelector_multipleHooks_executionOrder() {
    // given a KVO object
    let object = TestObject()

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    var order: [Int] = []
    object.fooClosure = {
      order.append(0)
    }

    // when intercept the method with multiple hooks
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(1)
      callOriginal()
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal()
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(3)
      callOriginal()
    }

    // when call the method
    object.foo()
    // then the hooks should be called in the order of the interceptors
    expect(order) == [1, 0, 2, 3]
  }

  func test_KVO_singleSelector_multipleHooks_executionOrder_originalInMiddle() {
    // given a KVO object
    let object = TestObject()

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    var order: [Int] = []
    object.fooClosure = {
      order.append(0)
    }

    // when intercept the method with multiple hooks
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(1)
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(2)
      callOriginal() // call original in middle
    }
    object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      order.append(3)
    }

    // when call the method
    object.foo()
    // then the hooks should be called in the order of the interceptors
    expect(order) == [1, 2, 0, 3] // the original method should be called in the middle
  }

  func test_KVO_instance_intercept_then_nonKVO_instance_intercept() {
    // given a KVO object with an interception
    let kvoObject = TestObject()
    let originalClassName = getClassName(kvoObject)

    let observation = kvoObject.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(kvoObject)) == "NSKVONotifying_\(originalClassName)"

    var kvoHookCount = 0
    let kvoToken = kvoObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      kvoHookCount += 1
      callOriginal()
    }
    expect(getClassName(kvoObject)) == "NSKVONotifying_\(originalClassName)"

    kvoObject.foo()
    expect(kvoHookCount) == 1
    expect(kvoObject.fooCallCount) == 1

    // when another non-KVO instance intercepts the same selector
    let plainObject = TestObject()
    let plainOriginalClassName = getClassName(plainObject)

    var plainHookCount = 0
    let plainToken = plainObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      plainHookCount += 1
      callOriginal()
    }
    expect(getClassName(plainObject)) == "ChouTiIMI_\(plainOriginalClassName)"

    // then both instances should invoke their hooks exactly once per call
    plainObject.foo()
    expect(plainHookCount) == 1
    expect(plainObject.fooCallCount) == 1

    kvoObject.foo()
    plainObject.foo()
    expect(kvoHookCount) == 2
    expect(kvoObject.fooCallCount) == 2
    expect(plainHookCount) == 2
    expect(plainObject.fooCallCount) == 2

    // cleanup
    plainToken.cancel()
    expect(getClassName(plainObject)) == plainOriginalClassName

    kvoToken.cancel()
    expect(getClassName(kvoObject)) == "NSKVONotifying_\(originalClassName)"

    observation.invalidate()
    expect(getClassName(kvoObject)) == originalClassName
  }

  func test_KVO_subclass_instance_then_base_instance_intercept() {
    // given a KVO subclass instance with an interception
    let subclassObject = TestObjectSubclass()
    let subclassOriginalClassName = getClassName(subclassObject)

    let observation = subclassObject.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(subclassObject)) == "NSKVONotifying_\(subclassOriginalClassName)"

    var subclassHookCount = 0
    let subclassToken = subclassObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      subclassHookCount += 1
      callOriginal()
    }
    expect(getClassName(subclassObject)) == "NSKVONotifying_\(subclassOriginalClassName)"

    subclassObject.foo()
    expect(subclassHookCount) == 1
    expect(subclassObject.subclassFooCallCount) == 1
    expect(subclassObject.fooCallCount) == 1

    // when a base instance intercepts the same selector
    let baseObject = TestObject()
    let baseOriginalClassName = getClassName(baseObject)

    var baseHookCount = 0
    let baseToken = baseObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      baseHookCount += 1
      callOriginal()
    }
    expect(getClassName(baseObject)) == "ChouTiIMI_\(baseOriginalClassName)"

    baseObject.foo()
    expect(baseHookCount) == 1
    expect(baseObject.fooCallCount) == 1

    // then both instances still invoke hooks once per call
    subclassObject.foo()
    baseObject.foo()
    expect(subclassHookCount) == 2
    expect(subclassObject.subclassFooCallCount) == 2
    expect(subclassObject.fooCallCount) == 2
    expect(baseHookCount) == 2
    expect(baseObject.fooCallCount) == 2

    // cleanup
    baseToken.cancel()
    expect(getClassName(baseObject)) == baseOriginalClassName

    subclassToken.cancel()
    expect(getClassName(subclassObject)) == "NSKVONotifying_\(subclassOriginalClassName)"

    observation.invalidate()
    expect(getClassName(subclassObject)) == subclassOriginalClassName
  }

  func test_KVO_base_instance_then_subclass_instance_intercept() {
    // given a KVO base instance with an interception
    let baseObject = TestObject()
    let baseOriginalClassName = getClassName(baseObject)

    let observation = baseObject.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(baseObject)) == "NSKVONotifying_\(baseOriginalClassName)"

    var baseHookCount = 0
    let baseToken = baseObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      baseHookCount += 1
      callOriginal()
    }
    expect(getClassName(baseObject)) == "NSKVONotifying_\(baseOriginalClassName)"

    baseObject.foo()
    expect(baseHookCount) == 1
    expect(baseObject.fooCallCount) == 1

    // when a non-KVO subclass instance intercepts the same selector
    let subclassObject = TestObjectSubclass()
    let subclassOriginalClassName = getClassName(subclassObject)

    var subclassHookCount = 0
    let subclassToken = subclassObject.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      subclassHookCount += 1
      callOriginal()
    }
    expect(getClassName(subclassObject)) == "ChouTiIMI_\(subclassOriginalClassName)"

    subclassObject.foo()
    expect(subclassHookCount) == 1
    expect(subclassObject.subclassFooCallCount) == 1
    expect(subclassObject.fooCallCount) == 1
    expect(baseHookCount) == 1

    // cleanup
    subclassToken.cancel()
    expect(getClassName(subclassObject)) == subclassOriginalClassName

    baseToken.cancel()
    expect(getClassName(baseObject)) == "NSKVONotifying_\(baseOriginalClassName)"

    observation.invalidate()
    expect(getClassName(baseObject)) == baseOriginalClassName
  }

  func test_KVO_inheritedMethod_twoClasses() {
    // given: a base instance and an instance of a subclass that inherits the method, both observed, then intercepted
    let selector = #selector(TestObject.foo)
    let originalIMP = methodImplementation(TestObject.self, selector)
    let object = TestObject()
    let subclassObject = TestObjectSelectorSubclass()
    let observations = [object, subclassObject].map { $0.observe(\.value) { _, _ in } }
    var hookCallCount = 0
    let token = object.intercept(selector: selector) { _, _, callOriginal in callOriginal() }
    let subclassToken = subclassObject.intercept(selector: selector) { _, _, callOriginal in
      hookCallCount += 1
      callOriginal()
    }

    // when: the base instance's interception is cancelled
    token.cancel()
    subclassObject.foo()

    // then: the subclass instance is still intercepted
    expect(hookCallCount) == 1
    expect(subclassObject.fooCallCount) == 1

    // when: the subclass instance's interception is cancelled
    subclassToken.cancel()

    // then: the original method is back
    expect(methodImplementation(TestObject.self, selector)) == originalIMP
    observations.forEach { $0.invalidate() }
  }

  func test_KVO_doesNotResolveMethodOnSuperclass() {
    // given: an observed object with a method that its superclass doesn't have
    let selector = #selector(ResolvingTestObjectSubclass.foo)
    let object = ResolvingTestObjectSubclass()
    let observation = object.observe(\.value) { _, _ in }

    // when: the method is intercepted, then cancelled
    let token = object.intercept(selector: selector) { _, _, callOriginal in callOriginal() }
    token.cancel()

    // then: the superclass isn't asked to resolve the method, which would run its code while the swizzle is locked
    expect(ResolvingTestObject.resolvedSelectors.contains(selector)) == false
    observation.invalidate()
  }

  func test_KVO_multipleSelectors() {
    // given a KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when intercept the methods
    var fooHooks = 0
    let fooToken = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      fooHooks += 1
      callOriginal()
    }
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when intercept the other method
    var barHooks = 0
    let barToken = object.intercept(selector: #selector(TestObject.bar)) { _, _, callOriginal in
      barHooks += 1
      callOriginal()
    }
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the methods
    object.foo()
    expect(fooHooks) == 1
    expect(barHooks) == 0
    expect(object.fooCallCount) == 1
    expect(object.barCallCount) == 0

    object.bar()
    expect(fooHooks) == 1
    expect(barHooks) == 1
    expect(object.fooCallCount) == 1
    expect(object.barCallCount) == 1

    // when cancel the tokens
    fooToken.cancel()
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    object.foo()
    expect(fooHooks) == 1
    expect(barHooks) == 1
    expect(object.fooCallCount) == 2
    expect(object.barCallCount) == 1

    barToken.cancel()
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    object.bar()
    expect(fooHooks) == 1
    expect(barHooks) == 1
    expect(object.fooCallCount) == 2
    expect(object.barCallCount) == 2

    // when invalidate KVO observation
    observation.invalidate()
    expect(getClassName(object)) == originalClassName
  }

  func test_KVO_selectorWithArguments_isIgnored() {
    // given a KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    var hookCount = 0
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer {
      Assert.resetTestAssertionFailureHandler()
    }

    // when intercept the method with arguments
    object.intercept(selector: #selector(TestObject.withArg(_:))) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }

    // then the assertion should be thrown
    expect(assertionMessage) == "intercept only supports void methods with no args"
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method with arguments
    object.withArg(2)

    // then the hook should not be called
    expect(hookCount) == 0
    expect(object.argCallCount) == 1
  }

  // MARK: - KVO + Intercept

  func test_intercept_KVO_then_unKVO_unintercept() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when setup KVO observation
    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    // then the class should be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_ChouTiIMI_\(originalClassName)"

    // when call the method
    object.foo()
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when invalidate KVO observation
    observation.invalidate()
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when call the method again
    object.foo()
    expect(hookCount) == 2
    expect(object.fooCallCount) == 2

    // when cancel the interception
    token.cancel()
    // then the class should be the original class
    expect(getClassName(object)) == originalClassName

    // when call the method again
    object.foo()
    expect(hookCount) == 2
    expect(object.fooCallCount) == 3
  }

  func test_intercept_KVO_then_unintercept_unKVO() {
    // given a non-KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when setup KVO observation
    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    // then the class should be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_ChouTiIMI_\(originalClassName)"

    // when call the method
    object.foo()
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when cancel the interception
    token.cancel()
    // then the class should still be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_ChouTiIMI_\(originalClassName)"

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2

    // when invalidate KVO observation
    observation.invalidate()
    // then the class should be the dynamic subclass
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 3

    // when intercept another method
    hookCount = 0
    let anotherToken = object.intercept(selector: #selector(TestObject.bar)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should still be the dynamic subclass (not reverted to the original class)
    expect(getClassName(object)) == "ChouTiIMI_\(originalClassName)"

    // when call the method
    object.bar()
    // then the hook should be called
    expect(hookCount) == 1
    expect(object.barCallCount) == 1

    // when cancel the interception
    anotherToken.cancel()
    // then the class should revert to the original class
    expect(getClassName(object)) == originalClassName

    // when call the method again
    object.bar()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.barCallCount) == 2
  }

  func test_KVO_intercept_then_unintercept_unKVO() {
    // given a KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should still be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method
    object.foo()
    // then the hook should be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when cancel the interception
    token.cancel()
    // then the class should still be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2

    // when invalidate KVO observation
    observation.invalidate()

    // then the class should be the original class
    expect(getClassName(object)) == originalClassName
  }

  func test_KVO_intercept_then_unKVO_unintercept() {
    // given a KVO object
    let object = TestObject()
    let originalClassName = getClassName(object)

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(TestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should still be the KVO class
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // when call the method
    object.foo()
    // then the hook should be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when invalidate KVO observation
    observation.invalidate()

    // then the class should be the original class
    expect(getClassName(object)) == originalClassName

    // when call the method again
    object.foo()
    // then the hook should still be called
    expect(hookCount) == 2
    expect(object.fooCallCount) == 2

    // when cancel the interception
    token.cancel()
    // then the class should still be the original class
    expect(getClassName(object)) == originalClassName

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 2
    expect(object.fooCallCount) == 3
  }

  func test_KVO_dealloc_without_unintercept_restores_originalIMP() {
    // capture the original IMP so we can verify it is restored after cleanup.
    let selector = #selector(TestObject.foo)
    guard let originalIMP = methodImplementation(TestObject.self, selector) else {
      fail("Failed to get original IMP")
      return
    }

    // keep tokens alive so cancellation does not happen before deallocation.
    var tokens: [CancellableToken] = []

    // create the second instance first and keep it alive to ensure the swizzle stays active
    // after the first instance deallocates.
    var object2: TestObject! = TestObject()
    weak let weakObject2 = object2
    var observation2: NSKeyValueObservation? = object2?.observe(\.value, options: [.new]) { _, _ in }
    _ = observation2
    let token2 = object2.intercept(selector: selector) { _, _, callOriginal in
      callOriginal()
    }
    tokens.append(token2)

    // create a first instance inside an autoreleasepool and let it deallocate without cancelling.
    weak var weakObject1: TestObject?
    autoreleasepool {
      let object1 = TestObject()
      weakObject1 = object1
      let observation1 = object1.observe(\.value, options: [.new]) { _, _ in }
      _ = observation1
      let token1 = object1.intercept(selector: selector) { _, _, callOriginal in
        callOriginal()
      }
      tokens.append(token1)
    }

    // then the first instance should be deallocated.
    expect(weakObject1) == nil

    // then the swizzle should still be active because object2 is alive.
    if let currentIMP = methodImplementation(TestObject.self, selector) {
      expect(currentIMP) != originalIMP
    }

    // now drop the last instance. then the original IMP should be restored.
    observation2 = nil
    object2 = nil
    expect(weakObject2) == nil

    if let restoredIMP = methodImplementation(TestObject.self, selector) {
      expect(restoredIMP) == originalIMP
    }
  }

  // MARK: - KVO Class Name

  func test_isKVOClassName_detectsKVOClassNames() {
    // KVO class names
    expect(InstanceMethodInterceptor.isKVOClassName("NSKVONotifying_MyClass")) == true
    expect(InstanceMethodInterceptor.isKVOClassName("NSKVONotifying_ChouTiIMI_MyClass")) == true
    expect(InstanceMethodInterceptor.isKVOClassName("..NSKVONotifying_MyModule.MyClass")) == true
    expect(InstanceMethodInterceptor.isKVOClassName("..NSKVONotifying_ChouTiIMI_MyModule.MyClass")) == true

    // non-KVO class names
    expect(InstanceMethodInterceptor.isKVOClassName("MyClass")) == false
    expect(InstanceMethodInterceptor.isKVOClassName("MyModule.MyClass")) == false
    expect(InstanceMethodInterceptor.isKVOClassName("ChouTiIMI_MyModule.MyClass")) == false
  }

  func test_KVO_topLevelClass_intercept_then_unintercept_unKVO() {
    // cancels the interception before removing KVO. If the KVO class is not detected, the interceptor's subclass ends up on
    // top of the KVO class, and removing KVO in that state hangs.

    // given a KVO object of a top-level class
    let object = InstanceMethodInterceptorTopLevelTestObject()
    let originalClassName = getClassName(object)
    expect(originalClassName) == "ChouTiTests.InstanceMethodInterceptorTopLevelTestObject"

    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation

    // the KVO class name may start with `..` on newer OS versions
    let kvoClassName = getClassName(object)
    expect(kvoClassName.hasSuffix("NSKVONotifying_\(originalClassName)")) == true

    // when intercept the method
    var hookCount = 0
    let token = object.intercept(selector: #selector(InstanceMethodInterceptorTopLevelTestObject.foo)) { _, _, callOriginal in
      hookCount += 1
      callOriginal()
    }
    // then the class should still be the KVO class
    expect(getClassName(object)) == kvoClassName

    // when call the method
    object.foo()
    // then the hook should be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 1

    // when cancel the interception
    token.cancel()
    // then the class should still be the KVO class
    expect(getClassName(object)) == kvoClassName

    // when call the method again
    object.foo()
    // then the hook should not be called
    expect(hookCount) == 1
    expect(object.fooCallCount) == 2

    // when invalidate KVO observation
    observation.invalidate()
    // then the class should be the original class
    expect(getClassName(object)) == originalClassName
  }

  // MARK: - Concurrency / Thread-Safety

  /// Creates `count` distinct runtime subclasses of `TestObject`, each with a unique name.
  ///
  /// Intercepting the same selector on instances of *distinct* classes produces distinct
  /// `(subclass, selector)` keys, so each one passes the per-key dedup guard and reaches
  /// `subclassMethodIMPs.append` for the first time — which is exactly the path the race is on.
  private func makeDistinctTestSubclasses(_ count: Int) -> [NSObject.Type] {
    var classes: [NSObject.Type] = []
    classes.reserveCapacity(count)
    for index in 0 ..< count {
      let name = "ChouTiIMITest_RaceSub_\(index)_\(UUID().uuidString.prefix(8))"
      guard let cls = objc_allocateClassPair(TestObject.self, name, 0) else {
        continue
      }
      objc_registerClassPair(cls)
      if let type = cls as? NSObject.Type {
        classes.append(type)
      }
    }
    return classes
  }

  func test_concurrent_intercept_distinctSubclasses_subclassMethodIMPs_isThreadSafe() {
    // Reveals the unguarded data race on `subclassMethodIMPs`: when distinct `(subclass, selector)`
    // pairs are intercepted concurrently, each passes the per-key dedup guard and reaches
    // `subclassMethodIMPs.append`, which (before the fix) mutated a shared Array with no lock.
    //
    // Run under `swift test --sanitize=thread` to catch the race deterministically, without TSan this
    // still exercises the path and asserts every interception worked.
    let classes = makeDistinctTestSubclasses(64)
    expect(classes.count) == 64

    let selector = #selector(TestObject.foo)
    let lock = NSLock()
    var totalHookCalls = 0

    DispatchQueue.concurrentPerform(iterations: classes.count) { index in
      let object = classes[index].init()
      let token = object.intercept(selector: selector) { _, _, callOriginal in
        lock.lock()
        totalHookCalls += 1
        lock.unlock()
        callOriginal()
      }
      (object as? TestObject)?.foo()
      token.cancel()
    }

    // every concurrent interception fired exactly once
    expect(totalHookCalls) == classes.count
  }

  func test_concurrent_KVO_intercept_cancel_restoresOriginalIMP() {
    // Exercises the KVO swizzle/restore transaction under concurrency. Before the single-lock fix,
    // `swizzle + increment` and `decrement + restore` were not atomic across the per-collection locks,
    // leaving a TOCTOU window that could skip a needed swizzle or restore/leak the wrong IMP.
    //
    // This is a *logical* race (each collection was individually locked, so there is no unsynchronized
    // memory access for ThreadSanitizer to flag). The most observable invariant is that once every
    // interception on a class/selector is cancelled, the original IMP is fully restored. Pre-fix this
    // would occasionally be left swizzled; post-fix it is deterministic.
    let selector = #selector(TestObject.foo)
    let originalIMP = methodImplementation(TestObject.self, selector)

    for _ in 0 ..< 30 {
      // keep both the objects and their observations alive for the whole round, so the cancel path
      // (not deallocation) drives the refcount down to zero.
      let pairs: [(TestObject, NSKeyValueObservation)] = (0 ..< 16).map { _ in
        let object = TestObject()
        let observation = object.observe(\.value, options: [.new]) { _, _ in }
        return (object, observation)
      }

      let tokensLock = NSLock()
      var tokens: [CancellableToken] = []

      let interceptGroup = DispatchGroup()
      for (object, _) in pairs {
        interceptGroup.enter()
        DispatchQueue.global().async {
          let token = object.intercept(selector: selector) { _, _, callOriginal in
            callOriginal()
          }
          tokensLock.lock()
          tokens.append(token)
          tokensLock.unlock()
          interceptGroup.leave()
        }
      }
      if interceptGroup.wait(timeout: .now() + 10) == .timedOut {
        fail("Timed out waiting for concurrent interceptions")
        return
      }

      let cancelGroup = DispatchGroup()
      for token in tokens {
        cancelGroup.enter()
        DispatchQueue.global().async {
          token.cancel()
          cancelGroup.leave()
        }
      }
      if cancelGroup.wait(timeout: .now() + 10) == .timedOut {
        fail("Timed out waiting for concurrent cancellations")
        return
      }

      for (_, observation) in pairs {
        observation.invalidate()
      }

      // once every interception is cancelled, the original class method must be fully restored.
      expect(methodImplementation(TestObject.self, selector)) == originalIMP
    }
  }

  func test_KVO_restoration_clobbersExternalSwizzle_documentsKnownLimitation() {
    // Documents a known limitation (inherent to any refcounted, non-chaining install/uninstall):
    // the KVO-path restore uses `method_setImplementation(originalMethod, savedOriginalIMP)`, which is
    // not chain-safe. If another swizzler replaces the same original-class method *after* we installed
    // ours, cancelling our interception restores our saved IMP and clobbers theirs.
    //
    // This test pins that behavior so any future move to chaining semantics is a conscious, reviewed change.
    let selector = #selector(TestObject.foo)
    let trueOriginalIMP = methodImplementation(TestObject.self, selector)

    let object = TestObject()
    let originalClassName = getClassName(object)
    let observation = object.observe(\.value, options: [.new]) { _, _ in }
    _ = observation
    expect(getClassName(object)) == "NSKVONotifying_\(originalClassName)"

    // intercept -> swizzles the original class method (TestObject.foo)
    let token = object.intercept(selector: selector) { _, _, callOriginal in
      callOriginal()
    }
    expect(methodImplementation(TestObject.self, selector)) != trueOriginalIMP

    // simulate another library swizzling the same original-class method *after* us.
    let externalBlock: @convention(block) (AnyObject) -> Void = { _ in }
    let externalIMP = imp_implementationWithBlock(externalBlock)
    guard let method = class_getInstanceMethod(TestObject.self, selector) else {
      fail("Failed to get method")
      return
    }
    method_setImplementation(method, externalIMP)
    expect(methodImplementation(TestObject.self, selector)) == externalIMP

    // cancel -> refcount hits zero -> we restore OUR saved original IMP, clobbering the external one.
    token.cancel()
    observation.invalidate()

    let restoredIMP = methodImplementation(TestObject.self, selector)
    expect(restoredIMP) == trueOriginalIMP // we restored the original we captured
    expect(restoredIMP) != externalIMP // the external swizzle was clobbered (the documented limitation)
  }
}

private func methodImplementation(_ cls: AnyClass, _ selector: Selector) -> IMP? {
  guard let method = class_getInstanceMethod(cls, selector) else {
    return nil
  }
  return method_getImplementation(method)
}

/// A top-level test class.
///
/// Nested and private test classes keep a mangled runtime name. A top-level class has a module-qualified runtime name instead,
/// e.g. `ChouTiTests.InstanceMethodInterceptorTopLevelTestObject`, whose KVO class name starts with `..` on newer OS versions.
final class InstanceMethodInterceptorTopLevelTestObject: NSObject {

  @objc dynamic var value: Int = 0

  private(set) var fooCallCount = 0

  @objc dynamic func foo() {
    fooCallCount += 1
  }
}
