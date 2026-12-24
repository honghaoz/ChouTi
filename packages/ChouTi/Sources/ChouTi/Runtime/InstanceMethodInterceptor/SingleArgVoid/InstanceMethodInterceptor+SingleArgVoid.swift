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
  /// - Returns: A cancellable token that can be used to cancel the interception.
  static func interceptWithArg(
    _ object: AnyObject,
    selector: Selector,
    argumentCount: Int = 1,
    block: @escaping InstanceMethodInvokeBlockWithArgAny,
    addSubclassOverride: (_ subclass: AnyClass, _ originalClass: AnyClass, _ selector: Selector) -> Void,
    swizzleOriginalMethod: (_ originalClass: AnyClass, _ selector: Selector) -> Void
  ) -> CancellableToken {
    guard let currentClass: AnyClass = object_getClass(object) else {
      ChouTi.assertFailure("Failed to get current class") // impossible as object is not nil
      return SimpleCancellableToken(cancel: { _ in })
    }

    let currentClassName = NSStringFromClass(currentClass)
    let isKVOClass = isKVOClassName(currentClassName)

    let state = state(for: object)

    let originalClass: AnyClass
    if let storedOriginalClass = state.originalClass {
      originalClass = storedOriginalClass
    } else if isKVOClass, let superClass = class_getSuperclass(currentClass) {
      // KVO class, use the superclass as the original class.
      let resolvedOriginalClass: AnyClass = resolveOriginalClass(from: superClass)
      originalClass = resolvedOriginalClass
      state.originalClass = resolvedOriginalClass
    } else {
      let resolvedOriginalClass: AnyClass = resolveOriginalClass(from: currentClass)
      originalClass = resolvedOriginalClass
      state.originalClass = resolvedOriginalClass
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to find method for selector", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    guard isVoidMethod(originalMethod, argumentCount: argumentCount) else {
      ChouTi.assertFailure("intercept only supports void methods with \(argumentCount == 1 ? "one arg" : "\(argumentCount) args")", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    guard state.hookBlocksBySelector[selector] == nil else {
      ChouTi.assertFailure("intercept only supports one signature per selector; existing no-arg hook found", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    let token = ValueCancellableToken(value: block) { [weak object] token in
      guard let object else {
        return
      }
      removeHookWithArg(from: object, selector: selector, token: token)
    }

    var hooks = state.hookBlocksBySelectorWithArg[selector] ?? HookBlocksWithArg()
    let needsSwizzle = hooks.isEmpty
    token.store(in: &hooks)
    state.hookBlocksBySelectorWithArg[selector] = hooks

    guard needsSwizzle else {
      return token
    }

    if isKVOClass {
      // KVO already isa-swizzled this instance, patch the original method instead.
      state.kvoSwizzledSelectors.insert(selector)

      if state.kvoDeallocationTokens[selector] == nil {
        let token = (object as? NSObject)?.onDeallocate {
          decrementKVOCallbackCount(for: originalClass, selector: selector)
        }
        if let token {
          state.kvoDeallocationTokens[selector] = token
        }
      }

      // Atomic transaction: install the original-method swizzle (once) and bump the KVO refcount together, so a
      // concurrent intercept/cancel on the same class/selector can never observe a half-applied state. See `kvoSwizzleLock`.
      kvoSwizzleLock.lock()
      swizzleOriginalMethod(originalClass, selector)
      incrementKVOCallbackCount(for: originalClass, selector: selector)
      kvoSwizzleLock.unlock()
    } else {
      // Non-KVO class, isa-swizzle to a dynamic subclass.
      let subclass: AnyClass = ensureSubclass(for: originalClass)
      object_setClass(object, subclass)
      addSubclassOverride(subclass, originalClass, selector)
    }

    return token
  }

  /// Removes a previously registered hook with arguments and cleans up swizzling if it's the last hook.
  private static func removeHookWithArg(from object: AnyObject, selector: Selector, token: ValueCancellableToken<InstanceMethodInvokeBlockWithArgAny>) {
    let state = state(for: object)
    guard var hooks = state.hookBlocksBySelectorWithArg[selector] else {
      return
    }

    token.remove(from: &hooks)

    if hooks.isEmpty {
      state.hookBlocksBySelectorWithArg.removeValue(forKey: selector)

      if let originalClass = state.originalClass, state.kvoSwizzledSelectors.contains(selector) {
        decrementKVOCallbackCount(for: originalClass, selector: selector)
        state.kvoSwizzledSelectors.remove(selector)
      }

      if let deallocToken = state.kvoDeallocationTokens[selector] {
        deallocToken.cancel()
        state.kvoDeallocationTokens.removeValue(forKey: selector)
      }
    } else {
      state.hookBlocksBySelectorWithArg[selector] = hooks
    }

    guard state.hookBlocksBySelector.isEmpty, state.hookBlocksBySelectorWithArg.isEmpty else {
      return
    }

    revertToOriginalClassIfNeeded(object: object, originalClass: state.originalClass)
    state.originalClass = nil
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

    guard let hooks = state.hookBlocksBySelectorWithArg[selector], hooks.isEmpty == false else {
      callOriginalOnce(arg)
      return
    }

    for token in hooks.values {
      token.value(object, selector, arg, callOriginalOnce)
    }
  }

  /// Validates if a method is void and takes a number of arguments.
  private static func isVoidMethod(_ method: Method, argumentCount: Int) -> Bool {
    // the first two arguments are self and _cmd
    guard method_getNumberOfArguments(method) == argumentCount + 2 else {
      return false
    }

    let returnType = method_copyReturnType(method)
    defer {
      free(returnType)
    }
    if String(cString: returnType) != "v" {
      return false
    }

    guard let selfType = method_copyArgumentType(method, 0),
          let cmdType = method_copyArgumentType(method, 1)
    else {
      return false
    }
    defer {
      free(selfType)
      free(cmdType)
    }

    return String(cString: selfType) == "@" && String(cString: cmdType) == ":"
  }
}
