//
//  InstanceMethodInterceptor+TwoObjectsVoid.swift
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
import ObjectiveC

extension InstanceMethodInterceptor {

  /// The two arguments of an intercepted method, passed through the interceptor as one value.
  private struct Arguments {

    let first: AnyObject?
    let second: AnyObject?
  }

  private typealias VoidMethodWithTwoObjectsIMP = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Void

  /// Intercepts a void instance method with two object arguments on the given object.
  static func intercept<Arg1, Arg2>(_ object: AnyObject, selector: Selector, block: @escaping InstanceMethodInvokeBlockWithTwoArgs<Arg1, Arg2>) -> CancellableToken {
    if let method = class_getInstanceMethod(object_getClass(object), selector), !takesObjects(method) {
      ChouTi.assertFailure("intercept only supports object args for a method with several args", metadata: [
        "selector": NSStringFromSelector(selector),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    guard supportsArgument(at: 0, of: selector, on: object, as: Arg1.self),
          supportsArgument(at: 1, of: selector, on: object, as: Arg2.self)
    else {
      return SimpleCancellableToken(cancel: { _ in })
    }

    return interceptWithArg(
      object,
      selector: selector,
      argumentCount: 2,
      block: { object, selector, arguments, callOriginal in
        guard let arguments = arguments as? Arguments else {
          ChouTi.assertFailure("unexpected arguments") // impossible, all callers pass `Arguments`
          return
        }
        guard let arg1 = cast(arguments.first, to: Arg1.self),
              let arg2 = cast(arguments.second, to: Arg2.self)
        else {
          ChouTi.assertFailure("intercept arg type mismatch", metadata: [
            "selector": NSStringFromSelector(selector),
            "expected": "\(Arg1.self), \(Arg2.self)",
            "actual": "\(typeDescription(of: arguments.first)), \(typeDescription(of: arguments.second))",
          ])
          return
        }

        block(object, selector, arg1, arg2) { arg1, arg2 in
          callOriginal(Arguments(first: bridgeToObject(arg1), second: bridgeToObject(arg2)))
        }
      },
      addSubclassOverride: addSubclassOverrideWithTwoObjectsIfNeeded,
      swizzleOriginalMethod: swizzleOriginalMethodWithTwoObjects
    )
  }

  /// Returns whether all arguments of a method, after self and _cmd, are objects.
  private static func takesObjects(_ method: Method) -> Bool {
    (2 ..< method_getNumberOfArguments(method)).allSatisfy { index in
      guard let type = method_copyArgumentType(method, index) else {
        return false
      }
      defer {
        free(type)
      }
      return String(cString: type).hasPrefix("@")
    }
  }

  /// Casts an argument to the type that the block expects.
  private static func cast<Arg>(_ object: AnyObject?, to type: Arg.Type) -> Arg? {
    // `nil` casts to `AnyObject` and `Any` as `NSNull`, which the original method would then get
    if object == nil, !(type is OptionalProtocol.Type) {
      return nil
    }
    return object as Any? as? Arg
  }

  /// Returns the type name of an argument, or "nil".
  private static func typeDescription(of object: AnyObject?) -> String {
    object.map { String(describing: type(of: $0)) } ?? "nil"
  }

  /// Bridges an argument, optional or not, to an object.
  private static func bridgeToObject<Arg>(_ arg: Arg) -> AnyObject? { // swiftformat:disable:this opaqueGenericParameters
    guard let optionalType = Arg.self as? OptionalProtocol.Type else {
      return arg as AnyObject
    }
    return optionalType.unwrap(arg).map { $0 as AnyObject }
  }

  /// Overrides the method (two object arguments) in the dynamic subclass, if it isn't overridden yet.
  ///
  /// - Important: The caller must hold `subclassLock`. This function does not lock.
  private static func addSubclassOverrideWithTwoObjectsIfNeeded(
    subclass: AnyClass,
    originalClass: AnyClass,
    selector: Selector
  ) {
    let key = "\(NSStringFromClass(subclass))|\(NSStringFromSelector(selector))"

    guard subclassSelectorOverrides.insert(key).inserted else {
      return
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to get original method for subclass override") // impossible
      return
    }

    let newIMP = makeIMPWithTwoObjects(selector: selector, originalIMP: method_getImplementation(originalMethod))
    class_addMethod(subclass, selector, newIMP, method_getTypeEncoding(originalMethod))
    subclassMethodIMPs.append(newIMP)
  }

  /// Swizzles the original class method (two object arguments) when KVO has already swizzled the instance.
  ///
  /// - Important: The caller must hold `kvoSwizzleLock` for the whole swizzle + increment transaction. This function
  ///   does not lock, it reads and mutates the swizzle bookkeeping under the caller's lock.
  private static func swizzleOriginalMethodWithTwoObjects(originalClass: AnyClass, selector: Selector) {
    let key = methodKey(originalClass: originalClass, selector: selector)

    if swizzledMethods.contains(key) {
      return
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to get method for original class swizzling") // impossible
      return
    }

    let originalIMP = method_getImplementation(originalMethod)
    let newIMP = makeIMPWithTwoObjects(selector: selector, originalIMP: originalIMP)
    method_setImplementation(originalMethod, newIMP)

    swizzledMethodOriginalIMPs[key] = originalIMP
    swizzledMethodIMPs[key] = newIMP
    swizzledMethods.insert(key)
  }

  /// Makes an implementation that runs the hooks around the original one.
  private static func makeIMPWithTwoObjects(selector: Selector, originalIMP: IMP) -> IMP {
    let originalImplementation = unsafeBitCast(originalIMP, to: VoidMethodWithTwoObjectsIMP.self)

    let newImplementation: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> Void = { object, arg1, arg2 in
      invokeHooksWithAnyArg(
        on: object,
        selector: selector,
        arg: Arguments(first: arg1, second: arg2),
        callOriginal: { arguments in
          guard let arguments = arguments as? Arguments else {
            ChouTi.assertFailure("unexpected arguments") // impossible, all callers pass `Arguments`
            return
          }
          originalImplementation(object, selector, arguments.first, arguments.second)
        }
      )
    }
    return imp_implementationWithBlock(newImplementation)
  }
}
