//
//  Expression+OptionalTests.swift
//  ChouTi
//
//  Created by Honghao Zhang on 12/21/26.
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
import XCTest

class Expression_OptionalTests: XCTestCase {

  // MARK: - Nil

  func test_nil_any() {
    // given: an optional of a type that isn't `Equatable`
    let value: Any? = 1
    let nilValue: Any? = nil

    // then: both match
    expect(value) != nil
    expect(nilValue) == nil
  }

  func test_nil_protocol() {
    // given: an optional delegate
    let value: FooDelegate? = Foo()
    let nilValue: FooDelegate? = nil

    // then: both match
    expect(value) != nil
    expect(nilValue) == nil
  }

  func test_nil_class() {
    // given: an optional object
    let value: Foo? = Foo()
    let nilValue: Foo? = nil

    // then: both match
    expect(value) != nil
    expect(nilValue) == nil
  }

  func test_nil_closure() {
    // given: an optional closure
    let value: (() -> Void)? = {}
    let nilValue: (() -> Void)? = nil

    // then: both match
    expect(value) != nil
    expect(nilValue) == nil
  }

  func test_nil_nestedOptional() {
    // given: a nested optional that holds nil
    let value: Int?? = .some(nil)

    // then: it's nil
    expect(value) == nil
  }

  // MARK: - Stored Expression

  func test_storedExpression_nil() {
    // given: stored expressions of optionals
    let value: Int? = 4
    let nilValue: Int? = nil
    let expression = expect(value)
    let nilExpression = expect(nilValue)

    // then: they support nil expectations
    expression != nil
    expression.toNot(beNil())
    nilExpression == nil
    nilExpression.to(beNil())
  }

  func test_storedExpression_equal() {
    // given: a stored expression of an optional
    let value: Int? = 4
    let expression = expect(value)

    // then: it supports expectations of the wrapped value
    expression == 4
    expression != 5
    expression.to(beEqual(to: 4))
    expression.toNot(beEqual(to: 5))
  }

  func test_storedExpression_comparison() {
    // given: a stored expression of an optional
    let value: Int? = 4
    let expression = expect(value)

    // then: it supports comparisons of the wrapped value
    expression > 3
    expression >= 4
    expression < 5
    expression <= 4
  }

  func test_storedExpression_identical() {
    // given: a stored expression of an optional object
    let foo = Foo()
    let value: Foo? = foo
    let expression = expect(value)

    // then: it supports identity expectations
    expression === foo
    expression !== Foo()
    expression !== nil
  }

  func test_storedExpression_type() {
    // given: a stored expression of an optional type
    let value: Any.Type? = Int.self
    let expression = expect(value)

    // then: it supports type expectations
    expression == Int.self
    expression != String.self
  }

  // MARK: - Literals

  func test_sumOfLiterals() {
    // given: an optional and a non-optional value
    let optionalValue: Double? = 16.75
    let value: Double = 16.75

    // then: both compile against a sum of mixed literals
    expect(optionalValue) == 10 + 3 + 2 + 1 + 0.75
    expect(optionalValue) != 10 + 3 + 2 + 0.75
    expect(value) == 10 + 3 + 2 + 1 + 0.75
    expect(value) > 10 + 3 + 2 + 0.75
  }
}

class Expression_OptionalFailureMessageTests: FailureCapturingTestCase {

  /// An implicitly unwrapped property with an overloaded name, as in `value(forKey:)`.
  private var value: Int!

  // MARK: - Nil

  func test_nil_any() {
    // given: an optional of a type that isn't `Equatable`
    let value: Any? = 1
    let nilValue: Any? = nil

    // then: a mismatch fails
    expect(value) == nil
    assertFailure(expectedMessage: #"failed - expect "1" to be nil"#)

    expect(nilValue) != nil
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  func test_nil_protocol() {
    // given: an optional delegate
    let value: FooDelegate? = Foo()
    let nilValue: FooDelegate? = nil

    // then: a mismatch fails
    expect(value) == nil
    assertFailure(expectedMessage: #"failed - expect "Foo" to be nil"#)

    expect(nilValue) != nil
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  func test_nil_class() {
    // given: an optional object
    let value: Foo? = Foo()
    let nilValue: Foo? = nil

    // then: a mismatch fails
    expect(value) == nil
    assertFailure(expectedMessage: #"failed - expect "Foo" to be nil"#)

    expect(nilValue) != nil
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  func test_nil_closure() {
    // given: an optional closure
    let value: (() -> Void)? = {}
    let nilValue: (() -> Void)? = nil

    // then: a mismatch fails
    expect(value) == nil
    assertFailure(expectedMessage: #"failed - expect "(Function)" to be nil"#)

    expect(nilValue) != nil
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  func test_nil_nestedOptional() {
    // given: a nested optional that holds nil
    let value: Int?? = .some(nil)

    // then: a mismatch fails
    expect(value) != nil
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  // MARK: - Stored Expression

  func test_storedExpression_nil() {
    // given: stored expressions of optionals
    let value: Int? = 4
    let nilValue: Int? = nil
    let expression = expect(value)
    let nilExpression = expect(nilValue)

    // then: a mismatch fails
    expression == nil
    assertFailure(expectedMessage: #"failed - expect "4" to be nil"#)

    nilExpression.toNot(beNil())
    assertFailure(expectedMessage: #"failed - expect "nil" to not be nil"#)
  }

  func test_storedExpression_equal() {
    // given: a stored expression of an optional
    let value: Int? = 4
    let expression = expect(value)

    // then: a mismatch fails
    expression.to(beEqual(to: 5))
    assertFailure(expectedMessage: #"failed - expect "4" to be equal to "5""#)
  }

  func test_storedExpression_comparison() {
    // given: a stored expression of an optional
    let value: Int? = 4
    let expression = expect(value)

    // then: a mismatch fails
    expression > 5
    assertFailure(expectedMessage: #"failed - expect "4" to be greater than "5""#)
  }

  func test_storedExpression_identical() {
    // given: a stored expression of an optional object
    let value: Foo? = Foo()
    let expression = expect(value)

    // then: a mismatch fails
    expression === nil
    assertFailure(expectedMessage: #"failed - expect "Foo" to be nil"#)
  }

  func test_storedExpression_type() {
    // given: a stored expression of an optional type
    let value: Any.Type? = Int.self
    let expression = expect(value)

    // then: a mismatch fails
    expression == String.self
    assertFailure(expectedMessage: #"failed - expect "Swift.Int" to be type "Swift.String""#)
  }

  // MARK: - Implicitly Unwrapped Optional

  func test_implicitlyUnwrappedOptional_comparison() {
    // given: a nil implicitly unwrapped property
    value = nil

    // then: a comparison fails without unwrapping the value
    expect(value) > 2
    assertFailure(expectedMessage: #"failed - expect "nil" to be greater than "2""#)

    expect(value) < 2
    assertFailure(expectedMessage: #"failed - expect "nil" to be less than "2""#)

    expect(value) >= 2
    assertFailure(expectedMessage: #"failed - expect "nil" to be greater than or equal to "2""#)

    expect(value) <= 2
    assertFailure(expectedMessage: #"failed - expect "nil" to be less than or equal to "2""#)
  }
}

private protocol FooDelegate: AnyObject {}

private final class Foo: FooDelegate, CustomStringConvertible {

  let description = "Foo"
}
