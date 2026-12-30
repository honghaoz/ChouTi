//
//  CancellableTokenTests.swift
//  ChouTi
//
//  Created by Honghao Zhang on 5/5/23.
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

import ChouTiTest

import ChouTi

final class CancellableTokenTests: XCTestCase {

  private final class TestToken: NSObject, CancellableToken {

    private(set) var isCancelled = false

    func cancel() {
      isCancelled = true
    }
  }

  func testCancel() {
    let token = TestToken()
    expect(token.isCancelled) == false
    token.cancel()
    expect(token.isCancelled) == true
  }

  func testStoreInCollection() {
    var collection: [TestToken] = []
    let token = TestToken()
    token.store(in: &collection)
    expect(collection.count) == 1
    expect(collection.first) === token
  }

  func testStoreInArray() {
    var array: [CancellableToken] = []
    let token = TestToken()
    token.store(in: &array)
    expect(array.count) == 1
    expect(array.first as? TestToken) === token
  }

  func testStoreInDictionary() {
    var dictionary = [ObjectIdentifier: TestToken]()
    let token = TestToken()
    token.store(in: &dictionary)
    expect(dictionary.count) == 1
    expect(dictionary[ObjectIdentifier(token)]) === token

    token.remove(from: &dictionary)
    expect(dictionary.count) == 0
  }

  func testStoreInOrderedDictionary() {
    var dictionary = OrderedDictionary<ObjectIdentifier, TestToken>()
    let token = TestToken()
    token.store(in: &dictionary)
    expect(dictionary.count) == 1
    expect(dictionary[ObjectIdentifier(token)]) === token
  }

  func testRemoveFromOrderedDictionary() {
    var dictionary = OrderedDictionary<ObjectIdentifier, TestToken>()
    let token = TestToken()
    token.store(in: &dictionary)
    token.remove(from: &dictionary)
    expect(dictionary.count) == 0
  }

  func testStoreInSet() {
    var set: Set<TestToken> = []
    let token = TestToken()
    token.store(in: &set)
    expect(set.count) == 1
    expect(set.contains(token)) == true
  }
}

final class SimpleCancellableTokenTests: XCTestCase {

  func test_cancel() {
    var isCancelled = false
    let token = SimpleCancellableToken { _ in
      isCancelled = true
    }
    expect(isCancelled) == false
    token.cancel()
    expect(isCancelled) == true
  }

  func test_cancelOnDeallocate() {
    var isCancelled = false
    var token: SimpleCancellableToken! = SimpleCancellableToken(cancelOnDeallocate: true) { _ in
      isCancelled = true
    }
    _ = token
    expect(isCancelled) == false
    token = nil
    expect(isCancelled) == true
  }

  func test_cancelOnDeallocate_false() {
    var isCancelled = false
    var token: SimpleCancellableToken! = SimpleCancellableToken(cancelOnDeallocate: false) { _ in
      isCancelled = true
    }
    _ = token
    expect(isCancelled) == false
    token = nil
    expect(isCancelled) == false
  }

  func test_description() {
    let token = SimpleCancellableToken { _ in }
    expect(token.description) == "SimpleCancellableToken(\(ChouTi.rawPointer(token)))"
  }

  func test_doubleCancelPrevention() {
    var cancelCount = 0
    let token = SimpleCancellableToken { _ in
      cancelCount += 1
    }

    // first cancel should work
    token.cancel()
    expect(cancelCount) == 1

    // second cancel should be ignored
    token.cancel()
    expect(cancelCount) == 1

    // third cancel should also be ignored
    token.cancel()
    expect(cancelCount) == 1
  }

  func test_cancel_fromSeveralThreads() {
    // given: many tokens
    let lock = UnfairLock()
    var cancelCount = 0
    let tokens = (0 ..< 10000).map { _ in
      SimpleCancellableToken { _ in
        lock.withLock { cancelCount += 1 }
      }
    }

    // when: several threads cancel all of them in the same order
    //
    // a cancelled token is quick to cancel again, so the threads catch up with the first one and cancel tokens together
    DispatchQueue.concurrentPerform(iterations: 8) { _ in
      tokens.forEach { $0.cancel() }
    }

    // then: each cancel block is called once
    expect(cancelCount) == tokens.count
  }

  func test_doubleCancelPrevention_manualThenDeallocate() {
    var cancelCount = 0
    var token: SimpleCancellableToken! = SimpleCancellableToken(cancelOnDeallocate: true) { _ in
      cancelCount += 1
    }

    // manual cancel first
    token.cancel()
    expect(cancelCount) == 1

    // deallocate should not trigger another cancel
    token = nil
    expect(cancelCount) == 1
  }
}

final class ValueCancellableTokenTests: XCTestCase {

  func test() {
    var isCancelled = false
    let token = ValueCancellableToken(value: "Test") { _ in
      isCancelled = true
    }
    expect(token.value) == "Test"
    expect(isCancelled) == false
    token.cancel()
    expect(isCancelled) == true

    let pattern = #"ValueCancellableToken<String>\(0x[0-9a-fA-F]+\)"#
    expect(token.description.range(of: pattern, options: .regularExpression), "\(token.description)") != nil
  }

  func test_cancelOnDeallocate() {
    var isCancelled = false
    var token: ValueCancellableToken? = ValueCancellableToken(value: "Test") { _ in
      isCancelled = true
    }
    _ = token
    expect(isCancelled) == false
    token = nil
    expect(isCancelled) == true
  }

  func test_cancelOnDeallocate_false() {
    var isCancelled = false
    var token: ValueCancellableToken? = ValueCancellableToken(value: "Test", cancelOnDeallocate: false) { _ in
      isCancelled = true
    }
    _ = token
    expect(isCancelled) == false
    token = nil
    expect(isCancelled) == false
  }

  func test_doubleCancelPrevention() {
    var cancelCount = 0
    let token = ValueCancellableToken(value: "Test") { _ in
      cancelCount += 1
    }

    // first cancel should work
    token.cancel()
    expect(cancelCount) == 1

    // second cancel should be ignored
    token.cancel()
    expect(cancelCount) == 1

    // third cancel should also be ignored
    token.cancel()
    expect(cancelCount) == 1
  }

  func test_doubleCancelPrevention_manualThenDeallocate() {
    var cancelCount = 0
    var token: ValueCancellableToken<String>! = ValueCancellableToken(value: "Test", cancelOnDeallocate: true) { _ in
      cancelCount += 1
    }

    // manual cancel first
    token.cancel()
    expect(cancelCount) == 1

    // deallocate should not trigger another cancel
    token = nil
    expect(cancelCount) == 1
  }
}

final class CancellableTokenGroupTests: XCTestCase {

  static var cancelIndex: Int = 0

  private final class TestToken: CancellableToken {

    private(set) var isCancelled = false
    private(set) var cancelIndex: Int = 0

    func cancel() {
      isCancelled = true
      CancellableTokenGroupTests.cancelIndex += 1
      cancelIndex = CancellableTokenGroupTests.cancelIndex
    }
  }

  func test() {
    let token1 = TestToken()
    let token2 = TestToken()
    let tokenGroup = CancellableTokenGroup(tokens: [token1, token2], cancel: { _ in })
    expect(token1.isCancelled) == false
    expect(token2.isCancelled) == false

    tokenGroup.cancel()

    expect(token1.isCancelled) == true
    expect(token2.isCancelled) == true
    expect(token1.cancelIndex) == 1
    expect(token2.cancelIndex) == 2

    let pattern = #"CancellableTokenGroup\(0x[0-9a-fA-F]+\)"#
    expect(tokenGroup.description.range(of: pattern, options: .regularExpression)) != nil
  }

  func test_cancelOnDeallocate() {
    let token1 = TestToken()
    let token2 = TestToken()
    var isCancelled = false
    var tokenGroup: CancellableTokenGroup? = CancellableTokenGroup(tokens: [token1, token2]) { _ in
      isCancelled = true
    }
    _ = tokenGroup
    expect(isCancelled) == false
    expect(token1.isCancelled) == false
    expect(token2.isCancelled) == false
    tokenGroup = nil
    expect(isCancelled) == true
    expect(token1.isCancelled) == true
    expect(token2.isCancelled) == true
  }

  func test_cancelOnDeallocate_false() {
    let token1 = TestToken()
    let token2 = TestToken()
    var isCancelled = false
    var tokenGroup: CancellableTokenGroup? = CancellableTokenGroup(tokens: [token1, token2], cancelOnDeallocate: false) { _ in
      isCancelled = true
    }
    _ = tokenGroup
    expect(isCancelled) == false
    expect(token1.isCancelled) == false
    expect(token2.isCancelled) == false
    tokenGroup = nil
    expect(isCancelled) == false
    expect(token1.isCancelled) == false
    expect(token2.isCancelled) == false
  }

  func test_description() {
    let tokenGroup = CancellableTokenGroup(tokens: [], cancel: { _ in })
    expect(tokenGroup.description) == "CancellableTokenGroup(\(ChouTi.rawPointer(tokenGroup)))"
  }

  func test_doubleCancelPrevention() {
    let token1 = TestToken()
    let token2 = TestToken()
    var groupCancelCount = 0
    let tokenGroup = CancellableTokenGroup(tokens: [token1, token2]) { _ in
      groupCancelCount += 1
    }

    // first cancel should work
    tokenGroup.cancel()
    expect(token1.isCancelled) == true
    expect(token2.isCancelled) == true
    expect(groupCancelCount) == 1

    // reset test tokens for verification
    let originalToken1CancelIndex = token1.cancelIndex
    let originalToken2CancelIndex = token2.cancelIndex

    // second cancel should be ignored - tokens shouldn't be cancelled again
    tokenGroup.cancel()
    expect(token1.cancelIndex) == originalToken1CancelIndex // should not change
    expect(token2.cancelIndex) == originalToken2CancelIndex // should not change
    expect(groupCancelCount) == 1 // should not increment

    // third cancel should also be ignored
    tokenGroup.cancel()
    expect(token1.cancelIndex) == originalToken1CancelIndex
    expect(token2.cancelIndex) == originalToken2CancelIndex
    expect(groupCancelCount) == 1
  }

  func test_doubleCancelPrevention_manualThenDeallocate() {
    let token1 = TestToken()
    let token2 = TestToken()
    var groupCancelCount = 0
    var tokenGroup: CancellableTokenGroup! = CancellableTokenGroup(tokens: [token1, token2], cancelOnDeallocate: true) { _ in
      groupCancelCount += 1
    }

    // manual cancel first
    tokenGroup.cancel()
    expect(token1.isCancelled) == true
    expect(token2.isCancelled) == true
    expect(groupCancelCount) == 1

    let originalToken1CancelIndex = token1.cancelIndex
    let originalToken2CancelIndex = token2.cancelIndex

    // deallocate should not trigger another cancel
    tokenGroup = nil
    expect(token1.cancelIndex) == originalToken1CancelIndex
    expect(token2.cancelIndex) == originalToken2CancelIndex
    expect(groupCancelCount) == 1
  }
}
