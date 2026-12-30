//
//  InstanceMethodInterceptor+SingleArgVoid.swift
//  ChouTi
//
//  Created by Honghao Zhang on 2/2/26.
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

/// Type-erased Optional handling used by the interceptors with arguments.
///
/// The interceptor erases arguments to `Any?` for dispatch. When the original
/// `Arg` is an `Optional<Wrapped>`, we still need to:
/// - construct `.none` for the correct Optional type
/// - wrap a non-nil `Any` into `Optional<Wrapped>`
/// - unwrap the Optional back to `Wrapped` for `callOriginal`
///
/// Swift doesn't expose these operations for `Optional` generically, so this
/// protocol provides a small runtime shim.
protocol OptionalProtocol {

  static var wrappedType: Any.Type { get }

  static func makeOptional(from value: Any) -> Any?

  static func makeNil() -> Any

  static func unwrap(_ value: Any) -> Any?
}

extension Optional: OptionalProtocol {

  static var wrappedType: Any.Type {
    Wrapped.self
  }

  static func makeOptional(from value: Any) -> Any? {
    guard let wrapped = value as? Wrapped else {
      return nil
    }
    return Optional(wrapped)
  }

  static func makeNil() -> Any {
    Optional<Wrapped>.none as Any // swiftformat:disable:this typeSugar
  }

  static func unwrap(_ value: Any) -> Any? {
    guard let optional = value as? Optional<Wrapped> else { // swiftformat:disable:this typeSugar swiftlint:disable:this syntactic_sugar
      return nil
    }
    switch optional {
    case .some(let wrapped):
      return wrapped
    case .none:
      return nil
    }
  }
}

extension InstanceMethodInterceptor {

  /// Intercepts a void, single-argument instance method on the given object.
  static func intercept<Arg>(_ object: AnyObject, selector: Selector, block: @escaping InstanceMethodInvokeBlockWithArg<Arg>) -> CancellableToken {
    guard supportsArgument(at: 0, of: selector, on: object, as: Arg.self) else {
      return SimpleCancellableToken(cancel: { _ in })
    }

    let erasedBlock: InstanceMethodInvokeBlockWithArgAny = { object, selector, arg, callOriginal in
      let optionalType = Arg.self as? OptionalProtocol.Type
      let callOriginalTyped: (Arg) -> Void = { value in
        if let optionalType {
          callOriginal(optionalType.unwrap(value))
        } else {
          callOriginal(value)
        }
      }

      if let typedArg = arg as? Arg {
        block(object, selector, typedArg, callOriginalTyped)
        return
      }

      if let optionalType {
        // NOTE:
        // `arg as? Arg` already succeeds for Optional types (including `nil`), so this
        // branch is typically unreachable in practice. We keep it as a defensive
        // fallback in case Swift casting behavior changes in the future.
        if arg == nil {
          let typedArg = optionalType.makeNil() as! Arg // swiftlint:disable:this force_cast
          block(object, selector, typedArg, callOriginalTyped)
          return
        }

        if let arg, let optionalValue = optionalType.makeOptional(from: arg) {
          let typedArg = optionalValue as! Arg // swiftlint:disable:this force_cast
          block(object, selector, typedArg, callOriginalTyped)
          return
        }
      }

      let actualTypeDescription: String
      if let arg {
        actualTypeDescription = String(describing: type(of: arg))
      } else {
        actualTypeDescription = "nil"
      }
      ChouTi.assertFailure("intercept arg type mismatch", metadata: [
        "selector": NSStringFromSelector(selector),
        "expected": String(describing: Arg.self),
        "actual": actualTypeDescription,
      ])
    }

    if Arg.self is OptionalProtocol.Type {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithOptionalObjectIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithOptionalObject
      )
    }

    // BEGIN GENERATED SINGLE ARG DISPATCH
    if Arg.self == Int.self {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithIntIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithInt
      )
    }
    if Arg.self == Bool.self {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithBoolIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithBool
      )
    }
    if Arg.self == CGSize.self {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithCGSizeIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithCGSize
      )
    }
    if Arg.self == CGRect.self {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithCGRectIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithCGRect
      )
    }
    if Arg.self is AnyObject.Type {
      return interceptWithArg(
        object,
        selector: selector,
        block: erasedBlock,
        addSubclassOverride: addSubclassOverrideWithObjectIfNeeded,
        swizzleOriginalMethod: swizzleOriginalMethodWithObject
      )
    }
    // END GENERATED SINGLE ARG DISPATCH

    ChouTi.assertFailure("intercept only supports void methods with one arg of supported types", metadata: [
      "selector": NSStringFromSelector(selector),
      "argType": String(describing: Arg.self),
    ])
    return SimpleCancellableToken(cancel: { _ in })
  }

  /// Returns whether an argument of a method can be passed as a type, and asserts if it can't.
  ///
  /// An Objective-C block can be passed as an object, such as `AnyObject?`, but doesn't cast to a Swift function type.
  ///
  /// - Parameters:
  ///   - index: The index of the argument, after self and _cmd.
  ///   - selector: The selector of the method.
  ///   - object: The object that has the method.
  ///   - type: The type to pass the argument as.
  /// - Returns: `false` if the argument is a block and the type can't hold it.
  static func supportsArgument<Arg>(at index: UInt32, of selector: Selector, on object: AnyObject, as type: Arg.Type) -> Bool { // swiftformat:disable:this opaqueGenericParameters
    guard let method = class_getInstanceMethod(object_getClass(object), selector),
          let encoding = method_copyArgumentType(method, index + 2)
    else {
      return true
    }
    defer {
      free(encoding)
    }

    let block: @convention(block) () -> Void = {}
    guard String(cString: encoding).hasPrefix("@?"), !(unsafeBitCast(block, to: AnyObject.self) is Arg) else {
      return true
    }
    ChouTi.assertFailure("intercept can't cast a block argument to the expected type, use AnyObject? instead", metadata: [
      "selector": NSStringFromSelector(selector),
      "argType": String(describing: type),
    ])
    return false
  }

  /// Intercepts a void instance method with arguments on the given object.
  ///
  /// - Parameters:
  ///   - object: The object to intercept the method on.
  ///   - selector: The selector to intercept.
  ///   - argumentCount: The number of arguments the method takes. Several arguments are passed to the block as one value.
  ///   - block: The block to call when the method is invoked.
  ///   - addSubclassOverride: Overrides the method in the dynamic subclass, for an object that KVO doesn't observe.
  ///   - swizzleOriginalMethod: Swizzles the method of the original class, for an object that KVO observes.
  /// - Returns: A cancellable token that can be used to cancel the interception. The interception stays if the token isn't kept.
  static func interceptWithArg(
    _ object: AnyObject,
    selector: Selector,
    argumentCount: Int = 1,
    block: @escaping InstanceMethodInvokeBlockWithArgAny,
    addSubclassOverride: (_ subclass: AnyClass, _ originalClass: AnyClass, _ selector: Selector) -> Void,
    swizzleOriginalMethod: (_ originalClass: AnyClass, _ selector: Selector) -> Void
  ) -> CancellableToken {
    addHook(
      block,
      to: \.hookBlocksBySelectorWithArg,
      of: object,
      selector: selector,
      argumentCount: argumentCount,
      addSubclassOverride: addSubclassOverride,
      swizzleOriginalMethod: swizzleOriginalMethod
    )
  }

  /// Invokes all hooks for a selector with arguments in registration order and ensures the original is called at most once.
  static func invokeHooksWithAnyArg(
    on object: AnyObject,
    selector: Selector,
    arg: Any?,
    callOriginal: @escaping (Any?) -> Void
  ) {
    guard let state = objc_getAssociatedObject(object, AssociateKey.state) as? State else {
      callOriginal(arg)
      return
    }

    let shouldInvokeHooks = enterReentrancyGuard(state: state, selector: selector)
    defer {
      exitReentrancyGuard(state: state, selector: selector)
    }

    if shouldInvokeHooks == false {
      callOriginal(arg)
      return
    }

    var didCallOriginal = false
    let callOriginalOnce: (Any?) -> Void = { value in
      guard didCallOriginal == false else {
        return
      }
      didCallOriginal = true
      callOriginal(value)
    }

    guard let hooks = state.withLock({ $0.hookBlocksBySelectorWithArg[selector] }), hooks.isEmpty == false else {
      callOriginalOnce(arg)
      return
    }

    for hook in hooks {
      hook.block(object, selector, arg, callOriginalOnce)
    }
  }
}
