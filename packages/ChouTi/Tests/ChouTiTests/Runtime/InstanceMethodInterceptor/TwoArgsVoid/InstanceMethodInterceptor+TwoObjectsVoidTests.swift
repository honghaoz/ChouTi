//
//  InstanceMethodInterceptor+TwoObjectsVoidTests.swift
//  ChouTi
//
//  Created by Honghao Zhang on 12/23/26.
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

import ChouTiTest

import ChouTi

class InstanceMethodInterceptor_TwoObjectsVoidTests: XCTestCase {

  private final class TestObject: NSObject {

    @objc dynamic var value: Int = 0

    private(set) var calls: [(object: NSObject, key: String?)] = []

    @objc dynamic func add(_ object: NSObject, forKey key: String?) {
      calls.append((object, key))
    }

    @objc dynamic func move(_ from: Int, to: Int) {}

    @objc dynamic func remove(_ key: String) {}

    private(set) var runCallCount = 0

    @objc dynamic func run(_ key: String?, completion: (() -> Void)?) {
      runCallCount += 1
      completion?()
    }
  }

  private let selector = #selector(TestObject.add(_:forKey:))

  func test_intercept() {
    // given: an object with an intercepted method
    let object = TestObject()
    let argument = NSObject()
    var hookCalls: [(object: NSObject, key: String?)] = []
    let token = object.intercept(selector: selector) { (_, _, object: NSObject, key: String?, callOriginal) in
      hookCalls.append((object, key))
      callOriginal(object, key)
    }

    // when: the method is called, with and without the optional argument
    object.add(argument, forKey: "key")
    object.add(argument, forKey: nil)

    // then: the block and the original method get the arguments
    expect(hookCalls.map(\.key)) == ["key", nil]
    expect(hookCalls.allSatisfy { $0.object === argument }) == true
    expect(object.calls.map(\.key)) == ["key", nil]
    expect(object.calls.allSatisfy { $0.object === argument }) == true

    // when: the interception is cancelled
    token.cancel()
    object.add(argument, forKey: "key")

    // then: only the original method is called, and the object has its class back
    expect(hookCalls.count) == 2
    expect(object.calls.count) == 3
    expect(object_getClass(object) === TestObject.self) == true
  }

  func test_intercept_changedArguments() {
    // given: a block that passes other arguments to the original method
    let object = TestObject()
    let otherArgument = NSObject()
    object.intercept(selector: selector) { (_, _, _: NSObject, _: String?, callOriginal) in
      callOriginal(otherArgument, nil)
    }

    // when: the method is called
    object.add(NSObject(), forKey: "key")

    // then: the original method gets the block's arguments
    expect(object.calls.count) == 1
    expect(object.calls.first?.object) === otherArgument
    expect(object.calls.first?.key) == nil
  }

  func test_intercept_severalBlocks() {
    // given: two blocks on the same method
    let object = TestObject()
    var order: [Int] = []
    for index in [1, 2] {
      object.intercept(selector: selector) { (_, _, object: NSObject, key: String?, callOriginal) in
        order.append(index)
        callOriginal(object, key)
      }
    }

    // when: the method is called
    object.add(NSObject(), forKey: "key")

    // then: the blocks run in order, and the original method runs once
    expect(order) == [1, 2]
    expect(object.calls.count) == 1
  }

  func test_intercept_observedByKVO() {
    // given: an object that KVO observes, and another object of the same class
    let object = TestObject()
    let otherObject = TestObject()
    let observation = object.observe(\.value) { _, _ in }
    var hookCallCount = 0
    let token = object.intercept(selector: selector) { (_, _, object: NSObject, key: String?, callOriginal) in
      hookCallCount += 1
      callOriginal(object, key)
    }

    // when: the method is called on both
    object.add(NSObject(), forKey: "key")
    otherObject.add(NSObject(), forKey: "key")

    // then: only the intercepted object runs the block
    expect(hookCallCount) == 1
    expect(object.calls.count) == 1
    expect(otherObject.calls.count) == 1

    // when: the interception is cancelled
    token.cancel()
    object.add(NSObject(), forKey: "key")

    // then: the original method is back
    expect(hookCallCount) == 1
    expect(object.calls.count) == 2
    observation.invalidate()
  }

  func test_intercept_unsupportedMethod() {
    for (selector, message) in [
      (#selector(TestObject.move(_:to:)), "intercept only supports object args for a method with several args"),
      (#selector(TestObject.remove(_:)), "intercept only supports void methods with 2 args"),
    ] {
      // given: a method that doesn't take two objects
      let object = TestObject()
      var assertionMessage: String?
      Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
        assertionMessage = message
      }
      defer { Assert.resetTestAssertionFailureHandler() }

      // when: it's intercepted
      object.intercept(selector: selector) { (_, _, _: NSObject, _: NSObject, _) in }

      // then: it asserts, and the object is left alone
      expect(assertionMessage) == message
      expect(object_getClass(object) === TestObject.self) == true
    }
  }

  func test_intercept_nilArgument_nonOptionalType() {
    // given: a block that expects non-optional arguments of the types that `nil` casts to
    let object = TestObject()
    var hookCallCount = 0
    object.intercept(selector: #selector(TestObject.run(_:completion:))) { (_, _, _: AnyObject, _: Any, _) in
      hookCallCount += 1
    }
    var assertionMessages: [String] = []
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessages.append(message)
    }
    defer { Assert.resetTestAssertionFailureHandler() }

    // when: the method is called with `nil` for either argument
    object.run(nil, completion: {})
    object.run("key", completion: nil)

    // then: it asserts without running the block
    expect(assertionMessages) == ["intercept arg type mismatch", "intercept arg type mismatch"]
    expect(hookCallCount) == 0
  }

  func test_intercept_blockArgument() {
    // given: a method with a block argument, intercepted with the argument as an object
    let object = TestObject()
    var hookCallCount = 0
    object.intercept(selector: #selector(TestObject.run(_:completion:))) { (_, _, key: String?, completion: AnyObject?, callOriginal) in
      hookCallCount += 1
      callOriginal(key, completion)
    }

    // when: the method is called
    var completionCallCount = 0
    object.run("key") { completionCallCount += 1 }

    // then: the original method gets the block
    expect(hookCallCount) == 1
    expect(object.runCallCount) == 1
    expect(completionCallCount) == 1
  }

  func test_intercept_blockArgument_functionType() {
    // given: a method with a block argument
    let object = TestObject()
    var assertionMessage: String?
    Assert.setTestAssertionFailureHandler { message, _, _, _, _ in
      assertionMessage = message
    }
    defer { Assert.resetTestAssertionFailureHandler() }

    // when: it's intercepted with the argument as a function type, then called
    object.intercept(selector: #selector(TestObject.run(_:completion:))) { (_, _, _: String?, _: (@convention(block) () -> Void)?, _) in }
    object.run("key", completion: {})

    // then: it asserts, and the original method still runs
    expect(assertionMessage) == "intercept can't cast a block argument to the expected type, use AnyObject? instead"
    expect(object.runCallCount) == 1
  }

  func test_intercept_mismatchedArgument() {
    // given: a block that expects another type
    let object = TestObject()
    var hookCallCount = 0
    object.intercept(selector: selector) { (_, _, _: NSNumber, _: String?, _) in
      hookCallCount += 1
    }
    var assertionMessage: String?
    var actualTypes: String?
    Assert.setTestAssertionFailureHandler { message, metadata, _, _, _ in
      assertionMessage = message
      actualTypes = metadata["actual"]
    }
    defer { Assert.resetTestAssertionFailureHandler() }

    // when: the method is called
    object.add(NSObject(), forKey: nil)

    // then: it asserts with the types, without running the block
    expect(assertionMessage) == "intercept arg type mismatch"
    expect(actualTypes) == "NSObject, nil"
    expect(hookCallCount) == 0
  }
}
