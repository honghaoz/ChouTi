//
//  InstanceMethodInterceptor+HookBlocksTests.swift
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

class InstanceMethodInterceptor_HookBlocksTests: XCTestCase {

  private final class TestObject: NSObject {

    @objc dynamic var value: Int = 0
    var observation: NSKeyValueObservation?

    private(set) var callCount = 0

    @objc dynamic func run() {
      callCount += 1
    }

    @objc dynamic func run(_ value: Int) {
      callCount += 1
    }

    @objc dynamic func run(_ object: NSObject, with other: NSObject) {
      callCount += 1
    }
  }

  /// A way to intercept a method.
  private struct Interception {

    let name: String
    let isObservedByKVO: Bool
    let selector: Selector
    let add: (_ object: TestObject, _ block: @escaping () -> Void) -> CancellableToken
    let call: (TestObject) -> Void

    func makeObject() -> TestObject {
      let object = TestObject()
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

  func test_addAndRemove() {
    // given: three blocks
    var hooks = InstanceMethodInterceptor.HookBlocks<() -> Int>()
    expect(hooks.isEmpty) == true
    let id1 = hooks.add { 1 }
    let id2 = hooks.add { 2 }
    let id3 = hooks.add { 3 }

    // then: they're in order
    expect(hooks.blocks.map { $0() }) == [1, 2, 3]

    // when: one is removed, and another one is added
    expect(hooks.remove(id2)?()) == 2
    _ = hooks.add { 4 }

    // then: the others keep their order, and a removed id isn't used again
    expect(hooks.blocks.map { $0() }) == [1, 3, 4]
    expect(hooks.remove(id2) == nil) == true
    expect(hooks.blocks.count) == 3

    // when: the rest is removed
    _ = hooks.remove(id1)
    _ = hooks.remove(id3)
    expect(hooks.isEmpty) == false
    _ = hooks.remove(id3 + 1)

    // then: it's empty
    expect(hooks.isEmpty) == true
  }

  // MARK: - Ownership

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
}
