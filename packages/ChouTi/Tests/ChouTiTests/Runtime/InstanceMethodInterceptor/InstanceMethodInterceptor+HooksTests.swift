//
//  InstanceMethodInterceptor+HooksTests.swift
//  ChouTi
//
//  Created by Honghao Zhang on 12/25/26.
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

@testable import ChouTi

class InstanceMethodInterceptor_HooksTests: XCTestCase {

  /// A counter that several threads can increment.
  private final class Counter {

    var value: Int { lock.withLock { count } }

    private let lock = UnfairLock()
    private var count = 0

    func increment() {
      lock.withLock { count += 1 }
    }
  }

  private final class TestObject: NSObject {

    @objc dynamic var value: Int = 0
    var observation: NSKeyValueObservation?

    var callCount: Int { calls.value }
    private let calls = Counter()

    @objc dynamic func run() {
      calls.increment()
    }

    @objc dynamic func run(_ value: Int) {
      calls.increment()
    }

    @objc dynamic func run(_ object: NSObject, with other: NSObject) {
      calls.increment()
    }
  }

  /// A way to intercept a method.
  private struct Interception {

    let name: String
    let isObservedByKVO: Bool
    let selector: Selector
    let add: (_ object: TestObject, _ block: @escaping () -> Void) -> CancellableToken
    let call: (TestObject) -> Void

    func makeObject(of type: TestObject.Type = TestObject.self) -> TestObject {
      let object = type.init()
      if isObservedByKVO {
        object.observation = object.observe(\.value) { _, _ in }
      }
      return object
    }
  }

  private let interceptions: [Interception] = [false, true].flatMap { isObservedByKVO in
    [
      Interception(
        name: "no argument, KVO: \(isObservedByKVO)",
        isObservedByKVO: isObservedByKVO,
        selector: #selector(TestObject.run as (TestObject) -> () -> Void),
        add: { object, block in
          object.intercept(selector: #selector(TestObject.run as (TestObject) -> () -> Void)) { _, _, callOriginal in
            block()
            callOriginal()
          }
        },
        call: { $0.run() }
      ),
      Interception(
        name: "one argument, KVO: \(isObservedByKVO)",
        isObservedByKVO: isObservedByKVO,
        selector: #selector(TestObject.run(_:)),
        add: { object, block in
          object.intercept(selector: #selector(TestObject.run(_:))) { (_, _, value: Int, callOriginal) in
            block()
            callOriginal(value)
          }
        },
        call: { $0.run(1) }
      ),
      Interception(
        name: "two arguments, KVO: \(isObservedByKVO)",
        isObservedByKVO: isObservedByKVO,
        selector: #selector(TestObject.run(_:with:)),
        add: { object, block in
          object.intercept(selector: #selector(TestObject.run(_:with:))) { (_, _, first: NSObject, second: NSObject, callOriginal) in
            block()
            callOriginal(first, second)
          }
        },
        call: { $0.run(NSObject(), with: NSObject()) }
      ),
    ]
  }

  func test_blockCancelsItself() {
    for interception in interceptions {
      // given: an object with a block that captures the object and its own token
      weak var weakObject: TestObject?
      weak var weakToken: CancellableToken?
      var blockCallCount = 0
      autoreleasepool {
        let object = interception.makeObject()
        weakObject = object
        var token: CancellableToken?
        token = interception.add(object) {
          blockCallCount += 1
          token?.cancel()
          _ = object
        }
        weakToken = token

        // when: the method is called twice, and the block cancels itself the first time
        interception.call(object)
        interception.call(object)

        // then: the block is called once, and the original method each time
        expect(blockCallCount, interception.name) == 1
        expect(object.callCount, interception.name) == 2
      }

      // then: everything is deallocated
      expect(weakToken == nil, interception.name) == true
      expect(weakObject == nil, interception.name) == true
    }
  }

  func test_blockCapturesItsToken_objectDeallocated() {
    for interception in interceptions {
      // given: an object with a block that captures its own token
      weak var weakToken: CancellableToken?
      weak var weakCaptured: NSObject?
      autoreleasepool {
        let object = interception.makeObject()
        let captured = NSObject()
        weakCaptured = captured
        var token: CancellableToken?
        token = interception.add(object) {
          token?.cancel()
          _ = captured
        }
        weakToken = token

        // when: the object is released, without a call
      }

      // then: the block and its token are deallocated
      expect(weakToken == nil, interception.name) == true
      expect(weakCaptured == nil, interception.name) == true
    }
  }

  func test_blockReleased_addsAnotherBlock() {
    for interception in interceptions {
      for hasOtherBlock in [false, true] {
        let description = "\(interception.name), other block: \(hasOtherBlock)"
        let originalImplementation = class_getMethodImplementation(TestObject.self, interception.selector)

        // given: an object with a block that keeps an object that intercepts again when it's deallocated
        let object = interception.makeObject()
        let otherToken = hasOtherBlock ? interception.add(object) {} : nil
        var blockCallCount = 0
        var newToken: CancellableToken?
        let token = autoreleasepool {
          let captured = NSObject()
          captured.onDeallocate {
            newToken = interception.add(object) { blockCallCount += 1 }
          }
          return interception.add(object) { _ = captured }
        }

        // when: the block is cancelled, and the method is called
        token.cancel()
        interception.call(object)

        // then: the new block is called
        expect(blockCallCount, description) == 1
        expect(object.callCount, description) == 1

        // when: the other blocks are cancelled too
        newToken?.cancel()
        otherToken?.cancel()
        interception.call(object)

        // then: only the original method is called, and the class has its method back
        expect(blockCallCount, description) == 1
        expect(object.callCount, description) == 2
        expect(class_getMethodImplementation(TestObject.self, interception.selector) == originalImplementation, description) == true
      }
    }
  }

  func test_tokenNotKept() {
    for interception in interceptions {
      // given: an object with a block whose token isn't kept
      let object = interception.makeObject()
      var blockCallCount = 0
      autoreleasepool {
        _ = interception.add(object) { blockCallCount += 1 }
      }

      // when: the method is called
      interception.call(object)

      // then: the block is still called
      expect(blockCallCount, interception.name) == 1
    }
  }

  func test_cancel_afterStateIsRemoved() {
    for interception in interceptions {
      // given: an object that loses its hooks, then gets a new one
      let object = interception.makeObject()
      let oldToken = interception.add(object) {}
      objc_removeAssociatedObjects(object)
      var blockCallCount = 0
      _ = interception.add(object) { blockCallCount += 1 }

      // when: the old hook is cancelled
      oldToken.cancel()
      interception.call(object)

      // then: the new one stays
      expect(blockCallCount, interception.name) == 1
      expect(object.callCount, interception.name) == 1
    }
  }

  func test_changesDuringCall() {
    for interception in interceptions {
      // given: an object whose first block cancels the second one and adds another one
      let object = interception.makeObject()
      var calls: [Int] = []
      var token2: CancellableToken?
      _ = interception.add(object) { [weak object] in
        calls.append(1)
        token2?.cancel()
        if let object, calls.count == 1 {
          _ = interception.add(object) { calls.append(3) }
        }
      }
      token2 = interception.add(object) { calls.append(2) }

      // when: the method is called
      interception.call(object)

      // then: the call keeps the blocks that it started with
      expect(calls, interception.name) == [1, 2]
      expect(object.callCount, interception.name) == 1

      // when: the method is called again
      interception.call(object)

      // then: it has the changes
      expect(calls, interception.name) == [1, 2, 1, 3]
      expect(object.callCount, interception.name) == 2
    }
  }

  // MARK: - Several Threads

  func test_addAndCancel_fromSeveralThreads() {
    let threadCount = 8
    for interception in interceptions {
      let originalImplementation = class_getMethodImplementation(TestObject.self, interception.selector)

      for _ in 0 ..< 100 {
        let object = interception.makeObject()
        let originalClass: AnyClass? = object_getClass(object)
        let blockCalls = Counter()
        let tokens = (0 ..< threadCount).map { _ in Box<CancellableToken?>(nil) }

        // when: several threads add a block to the object
        DispatchQueue.concurrentPerform(iterations: threadCount) { index in
          tokens[index].value = interception.add(object) { blockCalls.increment() }
        }
        interception.call(object)

        // then: a call runs all blocks, and the original method once
        expect(blockCalls.value, interception.name) == threadCount
        expect(object.callCount, interception.name) == 1

        // when: several threads cancel the blocks
        DispatchQueue.concurrentPerform(iterations: threadCount) { index in
          tokens[index].value?.cancel()
        }
        interception.call(object)

        // then: only the original method is called, and the object and its class are as before
        expect(blockCalls.value, interception.name) == threadCount
        expect(object.callCount, interception.name) == 2
        expect(object_getClass(object) === originalClass, interception.name) == true
        expect(class_getMethodImplementation(TestObject.self, interception.selector) == originalImplementation, interception.name) == true
      }
    }
  }

  func test_addToDifferentObjects_fromSeveralThreads() throws {
    let threadCount = 8
    for interception in interceptions {
      for _ in 0 ..< 50 {
        // given: several objects of a class that was never intercepted
        let newClass: AnyClass = try unwrap(objc_allocateClassPair(TestObject.self, "HooksTests_\(UUID().uuidString)", 0))
        objc_registerClassPair(newClass)
        let type = try unwrap(newClass as? TestObject.Type)
        let objects = (0 ..< threadCount).map { _ in interception.makeObject(of: type) }
        let blockCalls = objects.map { _ in Counter() }

        // when: each thread adds a block to its own object, and calls the method
        DispatchQueue.concurrentPerform(iterations: threadCount) { index in
          _ = interception.add(objects[index]) { blockCalls[index].increment() }
          interception.call(objects[index])
        }

        // then: each block is called once
        expect(blockCalls.map(\.value), interception.name) == Array(repeating: 1, count: threadCount)
        expect(objects.map(\.callCount), interception.name) == Array(repeating: 1, count: threadCount)
      }
    }
  }

  func test_addCallAndCancel_fromSeveralThreads() {
    let threadCount = 8
    let roundCount = 200
    for interception in interceptions {
      let originalImplementation = class_getMethodImplementation(TestObject.self, interception.selector)
      let object = interception.makeObject()
      let originalClass: AnyClass? = object_getClass(object)
      let missedCalls = Counter()

      // when: several threads add a block, call the method and cancel the block, over and over
      DispatchQueue.concurrentPerform(iterations: threadCount) { _ in
        for _ in 0 ..< roundCount {
          // other threads' calls run the block too, so count only this thread's call
          let thread = Thread.current
          let blockCalls = Counter()
          let token = interception.add(object) {
            if Thread.current === thread {
              blockCalls.increment()
            }
          }
          interception.call(object)
          if blockCalls.value != 1 {
            missedCalls.increment()
          }
          token.cancel()
        }
      }

      // then: each call ran the block that its thread added, and the original method once
      expect(missedCalls.value, interception.name) == 0
      expect(object.callCount, interception.name) == threadCount * roundCount

      // then: the object and its class are as before
      expect(object_getClass(object) === originalClass, interception.name) == true
      expect(class_getMethodImplementation(TestObject.self, interception.selector) == originalImplementation, interception.name) == true
    }
  }
}
