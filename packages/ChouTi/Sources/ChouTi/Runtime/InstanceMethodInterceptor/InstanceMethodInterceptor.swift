//
//  InstanceMethodInterceptor.swift
//  ChouTi
//
//  Created by Honghao Zhang on 1/31/26.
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

public typealias InstanceMethodInvokeBlock = (_ object: AnyObject, _ selector: Selector, _ callOriginal: @escaping () -> Void) -> Void
public typealias InstanceMethodInvokeBlockWithArg<Arg> = (_ object: AnyObject, _ selector: Selector, _ arg: Arg, _ callOriginal: @escaping (Arg) -> Void) -> Void
public typealias InstanceMethodInvokeBlockWithTwoArgs<Arg1, Arg2> = (_ object: AnyObject, _ selector: Selector, _ arg1: Arg1, _ arg2: Arg2, _ callOriginal: @escaping (Arg1, Arg2) -> Void) -> Void

// NOTE: Single-arg void interceptors live under Runtime/InstanceMethodInterceptor/SingleArgVoid.
// NOTE: Two-arg void interceptors live under Runtime/InstanceMethodInterceptor/TwoArgsVoid.

public extension NSObject {

  /// Intercepts a void, no-argument instance method on this object.
  ///
  /// This method could be called on the same selector multiple times, the block will be called in the order of the calls.
  ///
  /// The interceptor receives a `callOriginal` callback that invokes the original implementation. If multiple interceptors
  /// are registered for the same selector, all interceptors run regardless of whether any of them calls `callOriginal`.
  /// The original implementation is executed at most once per invocation.
  ///
  /// Several threads can intercept the same object, cancel its interceptions and call its methods at the same time.
  ///
  /// - Parameters:
  ///   - selector: The selector to intercept. The selector must be a void method with no arguments.
  ///   - block: The block to call when the method is invoked. The block will be called with the object, the selector, and a callback to call the original method.
  /// - Returns: A cancellable token that can be used to cancel the interception. The interception stays if the token isn't kept.
  @discardableResult
  func intercept(selector: Selector, block: @escaping InstanceMethodInvokeBlock) -> CancellableToken {
    InstanceMethodInterceptor.intercept(self, selector: selector, block: block)
  }

  /// Intercepts a void, single-argument instance method on this object.
  ///
  /// This method could be called on the same selector multiple times, the block will be called in the order of the calls.
  ///
  /// The interceptor receives a `callOriginal` callback that invokes the original implementation. If multiple interceptors
  /// are registered for the same selector, all interceptors run regardless of whether any of them calls `callOriginal`.
  /// The original implementation is executed at most once per invocation.
  ///
  /// Several threads can intercept the same object, cancel its interceptions and call its methods at the same time.
  ///
  /// - Parameters:
  ///   - selector: The selector to intercept. The selector must be a void method with a single argument.
  ///   - block: The block to call when the method is invoked. The block will be called with the object, the selector, the argument, and a callback to call the original method.
  /// - Returns: A cancellable token that can be used to cancel the interception. The interception stays if the token isn't kept.
  @discardableResult
  func intercept<Arg>(selector: Selector, block: @escaping InstanceMethodInvokeBlockWithArg<Arg>) -> CancellableToken { // swiftformat:disable:this opaqueGenericParameters
    InstanceMethodInterceptor.intercept(self, selector: selector, block: block)
  }

  /// Intercepts a void instance method with two object arguments on this object.
  ///
  /// Either argument can be optional. Swift types that bridge to an object, such as `String`, are supported.
  ///
  /// This method could be called on the same selector multiple times, the block will be called in the order of the calls.
  ///
  /// The interceptor receives a `callOriginal` callback that invokes the original implementation. If multiple interceptors
  /// are registered for the same selector, all interceptors run regardless of whether any of them calls `callOriginal`.
  /// The original implementation is executed at most once per invocation.
  ///
  /// Several threads can intercept the same object, cancel its interceptions and call its methods at the same time.
  ///
  /// Example:
  /// ```swift
  /// layer.intercept(selector: #selector(CALayer.add(_:forKey:))) { (_, _, animation: CAAnimation, key: String?, callOriginal) in
  ///   callOriginal(animation, key)
  /// }
  /// ```
  ///
  /// - Parameters:
  ///   - selector: The selector to intercept. The selector must be a void method with two object arguments.
  ///   - block: The block to call when the method is invoked. The block will be called with the object, the selector, the arguments, and a callback to call the original method.
  /// - Returns: A cancellable token that can be used to cancel the interception. The interception stays if the token isn't kept.
  @discardableResult
  func intercept<Arg1, Arg2>(selector: Selector, block: @escaping InstanceMethodInvokeBlockWithTwoArgs<Arg1, Arg2>) -> CancellableToken { // swiftformat:disable:this opaqueGenericParameters
    InstanceMethodInterceptor.intercept(self, selector: selector, block: block)
  }
}

/// The instance method interceptor.
///
/// The interceptor uses isa swizzling to intercept the method. It's important to understand how this interacts with
/// KVO (Key-Value Observing), which also uses isa-swizzling.
///
/// Ideal pattern:
/// 1. Call `intercept(_:selector:block:)` first. The class becomes: ChouTiIMI_<OriginalClass>
/// 2. Setup KVO observation later. The class becomes: NSKVONotifying_ChouTiIMI_<OriginalClass>
/// 3. Remove KVO observation later. The class becomes: ChouTiIMI_<OriginalClass>
/// 4. Cancel the interception later. The class reverts to the original class: <OriginalClass>
///
/// Other patterns are also supported, but may not be as clean.
///
/// - Pattern 1: Intercept first, then KVO:
///   1. Call `intercept(_:selector:block:)` -> class becomes: ChouTiIMI_<OriginalClass>
///   2. Setup KVO observation -> class becomes: NSKVONotifying_ChouTiIMI_<OriginalClass>
///   3. Cancel the interception -> class stays: NSKVONotifying_ChouTiIMI_<OriginalClass>
///   4. Remove KVO observation -> class becomes: ChouTiIMI_<OriginalClass> (won't revert to the original class)
///
///   This pattern ended up with a subclass of the original class. To revert to the original class, you can call
///   `intercept(_:selector:block:)` again then cancel it.
///
/// - Pattern 2: KVO first, then intercept:
///   1. Setup KVO observation -> class becomes: NSKVONotifying_<OriginalClass>
///   2. Call `intercept(_:selector:block:)` -> class stays: NSKVONotifying_<OriginalClass> (the original class's method is swizzled)
///   3. Cancel the interception -> class stays: NSKVONotifying_<OriginalClass> (the original class's method is restored)
///   4. Remove KVO observation -> class becomes: <OriginalClass>
///
///   This pattern could be ended up with a clean state. However, during the process, the original class method is modified,
///   which may break other mechanisms that also modify the same method on the original class.
enum InstanceMethodInterceptor {

  typealias InstanceMethodInvokeBlockWithArgAny = (_ object: AnyObject, _ selector: Selector, _ arg: Any?, _ callOriginal: @escaping (Any?) -> Void) -> Void

  /// An intercepted method's block.
  ///
  /// The object's state holds the hook, and the hook's token doesn't, so a block can capture its own token without leaking.
  final class Hook<Block> {

    let block: Block

    init(_ block: Block) {
      self.block = block
    }
  }

  private typealias VoidMethodIMP = @convention(c) (AnyObject, Selector) -> Void

  /// The interception state of an object.
  ///
  /// An object's hooks can be added, cancelled and called on different threads, so the content is only accessible while
  /// the state's lock is held.
  final class State {

    struct Content {

      /// The "true" original class for this instance (before any isa-swizzle).
      var originalClass: AnyClass?

      /// Hooks registered for each selector on this instance.
      var hookBlocksBySelector: [Selector: [Hook<InstanceMethodInvokeBlock>]] = [:]

      /// Hooks registered for each selector with arguments on this instance. Two arguments are passed as one value.
      var hookBlocksBySelectorWithArg: [Selector: [Hook<InstanceMethodInvokeBlockWithArgAny>]] = [:]

      /// Track selectors swizzled via KVO path for cleanup.
      var kvoSwizzledSelectors: Set<Selector> = []

      /// Track deallocation tokens for KVO swizzling cleanup.
      var kvoDeallocationTokens: [Selector: CancellableToken] = [:]
    }

    private let lock = UnfairLock()
    private var content = Content()

    /// Accesses the content while the lock is held.
    ///
    /// - Important: The block must not run or release a hook. A hook can intercept the same object again, which needs the lock.
    func withLock<R>(_ block: (inout Content) -> R) -> R {
      lock.withLock { block(&content) }
    }
  }

  enum AssociateKey {
    static let state = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
  }

  private static let stateLock = NSLock()

  static func state(for object: AnyObject) -> State {
    stateLock.lock()
    defer {
      stateLock.unlock()
    }

    if let existing = objc_getAssociatedObject(object, AssociateKey.state) as? State {
      return existing
    }

    let newState = State()
    objc_setAssociatedObject(object, AssociateKey.state, newState, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return newState
  }

  /// Intercepts a void, no-argument instance method on the given object.
  static func intercept(_ object: AnyObject, selector: Selector, block: @escaping InstanceMethodInvokeBlock) -> CancellableToken {
    addHook(
      block,
      to: \.hookBlocksBySelector,
      of: object,
      selector: selector,
      argumentCount: 0,
      addSubclassOverride: addSubclassOverrideIfNeeded,
      swizzleOriginalMethod: swizzleOriginalMethod
    )
  }

  /// Adds a hook to a table of hooks, and swizzles the method if it's the selector's first hook.
  ///
  /// - Parameters:
  ///   - block: The block of the hook.
  ///   - table: The table of the object's state to add the hook to.
  ///   - object: The object that the hook is for.
  ///   - selector: The selector of the method.
  ///   - argumentCount: The number of arguments the method takes.
  ///   - addSubclassOverride: Overrides the method in the dynamic subclass, for an object that KVO doesn't observe.
  ///   - swizzleOriginalMethod: Swizzles the method of the original class, for an object that KVO observes.
  /// - Returns: A token to remove the hook.
  static func addHook<Block>(_ block: Block,
                             to table: WritableKeyPath<State.Content, [Selector: [Hook<Block>]]>,
                             of object: AnyObject,
                             selector: Selector,
                             argumentCount: Int,
                             addSubclassOverride: (_ subclass: AnyClass, _ originalClass: AnyClass, _ selector: Selector) -> Void,
                             swizzleOriginalMethod: (_ originalClass: AnyClass, _ selector: Selector) -> Void) -> CancellableToken
  {
    let state = state(for: object)

    guard let originalClass = originalClass(of: object, state: state) else {
      ChouTi.assertFailure("Failed to get current class") // impossible as object is not nil
      return SimpleCancellableToken(cancel: { _ in })
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to find method for selector", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    guard isVoidMethod(originalMethod, argumentCount: argumentCount) else {
      let arguments = switch argumentCount {
      case 0:
        "no args"
      case 1:
        "one arg"
      default:
        "\(argumentCount) args"
      }
      ChouTi.assertFailure("intercept only supports void methods with \(arguments)", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    let hook = Hook(block)

    // atomic transaction: add the hook and swizzle the method together, so a concurrent cancel can't revert the class
    // in between.
    let isAdded = state.withLock { content in
      if content[keyPath: table][selector] != nil {
        content[keyPath: table][selector]?.append(hook)
        return true
      }

      guard content.hookBlocksBySelector[selector] == nil, content.hookBlocksBySelectorWithArg[selector] == nil else {
        return false // the other table has hooks for the selector
      }

      content[keyPath: table][selector] = [hook]
      content.originalClass = originalClass
      swizzle(
        object,
        content: &content,
        originalClass: originalClass,
        selector: selector,
        addSubclassOverride: addSubclassOverride,
        swizzleOriginalMethod: swizzleOriginalMethod
      )
      return true
    }

    guard isAdded else {
      ChouTi.assertFailure("intercept only supports one signature per selector; existing \(argumentCount == 0 ? "hook with arguments" : "no-arg hook") found", metadata: [
        "selector": NSStringFromSelector(selector),
        "class": NSStringFromClass(originalClass),
      ])
      return SimpleCancellableToken(cancel: { _ in })
    }

    return SimpleCancellableToken(cancelOnDeallocate: false) { [weak object, weak hook] _ in
      guard let object, let hook else {
        return
      }
      // releasing the block can add another hook, so release it after the cleanup
      withExtendedLifetime(hook) {
        removeHook(hook, from: table, of: object, selector: selector)
      }
    }
  }

  /// Returns the class that the object has without any isa-swizzle.
  private static func originalClass(of object: AnyObject, state: State) -> AnyClass? {
    if let originalClass = state.withLock({ $0.originalClass }) {
      return originalClass
    }

    guard let currentClass: AnyClass = object_getClass(object) else {
      return nil
    }
    if isKVOClassName(NSStringFromClass(currentClass)), let superClass = class_getSuperclass(currentClass) {
      // KVO class, use the superclass as the original class.
      return resolveOriginalClass(from: superClass)
    }
    return resolveOriginalClass(from: currentClass)
  }

  /// Makes calls of a method on the object run its hooks.
  private static func swizzle(_ object: AnyObject,
                              content: inout State.Content,
                              originalClass: AnyClass,
                              selector: Selector,
                              addSubclassOverride: (_ subclass: AnyClass, _ originalClass: AnyClass, _ selector: Selector) -> Void,
                              swizzleOriginalMethod: (_ originalClass: AnyClass, _ selector: Selector) -> Void)
  {
    if let currentClass = object_getClass(object), isKVOClassName(NSStringFromClass(currentClass)) {
      // KVO already isa-swizzled this instance, patch the original method instead.
      content.kvoSwizzledSelectors.insert(selector)

      if content.kvoDeallocationTokens[selector] == nil {
        // observe deallocation to handle deallocation before token cancellation
        //
        // the instance can deallocate without its tokens being cancelled, and then `removeHook` doesn't decrement the
        // callback count.
        let token = (object as? NSObject)?.onDeallocate {
          decrementKVOCallbackCount(for: originalClass, selector: selector)
        }
        if let token {
          content.kvoDeallocationTokens[selector] = token
        }
      }

      // atomic transaction: install the original-method swizzle (once) and bump the KVO refcount together, so a
      // concurrent intercept/cancel on the same class/selector can never observe a half-applied state. See `kvoSwizzleLock`.
      kvoSwizzleLock.lock()
      swizzleOriginalMethod(originalClass, selector)
      incrementKVOCallbackCount(for: originalClass, selector: selector)
      kvoSwizzleLock.unlock()
    } else {
      // Non-KVO class, isa-swizzle to a dynamic subclass.
      //
      // atomic transaction: create the subclass and override the method together, so a concurrent intercept on another
      // object of the class can't create the subclass again, or use it before it has the override.
      subclassLock.lock()
      let subclass: AnyClass = ensureSubclass(for: originalClass)
      addSubclassOverride(subclass, originalClass, selector)
      subclassLock.unlock()

      object_setClass(object, subclass)
    }
  }

  /// Removes a hook from a table of hooks, and cleans up swizzling if it's the last hook.
  private static func removeHook<Block>(_ hook: Hook<Block>,
                                        from table: WritableKeyPath<State.Content, [Selector: [Hook<Block>]]>,
                                        of object: AnyObject,
                                        selector: Selector)
  {
    state(for: object).withLock { content in
      guard var hooks = content[keyPath: table][selector] else {
        return
      }

      hooks.removeAll { $0 === hook }

      guard hooks.isEmpty else {
        content[keyPath: table][selector] = hooks
        return
      }
      content[keyPath: table].removeValue(forKey: selector)

      if let originalClass = content.originalClass, content.kvoSwizzledSelectors.contains(selector) {
        decrementKVOCallbackCount(for: originalClass, selector: selector)
        content.kvoSwizzledSelectors.remove(selector)
      }

      if let deallocToken = content.kvoDeallocationTokens[selector] {
        deallocToken.cancel()
        content.kvoDeallocationTokens.removeValue(forKey: selector)
      }

      guard content.hookBlocksBySelector.isEmpty, content.hookBlocksBySelectorWithArg.isEmpty else {
        return
      }

      revertToOriginalClassIfNeeded(object: object, originalClass: content.originalClass)
      content.originalClass = nil
    }
  }

  /// Invokes all hooks for a selector in registration order and ensures the original is called at most once.
  private static func invokeHooks(on object: AnyObject, selector: Selector, callOriginal: @escaping () -> Void) {
    guard let state = objc_getAssociatedObject(object, AssociateKey.state) as? State else {
      callOriginal()
      return
    }

    // prevent infinite recursion when a hook re‑enters the same selector on the same thread, but still allow concurrent
    // calls on different threads to run hooks.
    let shouldInvokeHooks = enterReentrancyGuard(state: state, selector: selector)
    defer {
      exitReentrancyGuard(state: state, selector: selector)
    }

    if shouldInvokeHooks == false {
      callOriginal()
      return
    }

    var didCallOriginal = false
    let callOriginalOnce = {
      guard didCallOriginal == false else {
        return
      }
      didCallOriginal = true
      callOriginal()
    }

    guard let hooks = state.withLock({ $0.hookBlocksBySelector[selector] }), hooks.isEmpty == false else {
      callOriginalOnce()
      return
    }

    for hook in hooks {
      hook.block(object, selector, callOriginalOnce)
    }
  }

  // MARK: - Subclassing

  private enum Constants {

    /// The prefix for the dynamic subclasses created by this interceptor.
    static let subclassPrefix = "ChouTiIMI_"

    /// The marker in KVO dynamic subclass names.
    static let kvoSubclassMarker = "NSKVONotifying_"
  }

  // MARK: - Reentrancy Guard

  /// Records “this thread is now inside selector X for object/state Y” and returns whether hooks should run.
  static func enterReentrancyGuard(state: State, selector: Selector) -> Bool {
    let threadDict = Thread.current.threadDictionary // per‑thread storage,
    let stateKey = NSValue(nonretainedObject: state)
    let selectorKey = NSStringFromSelector(selector) as NSString

    let selectorCounts: NSMutableDictionary
    if let existing = threadDict[stateKey] as? NSMutableDictionary {
      selectorCounts = existing
    } else {
      let newCounts = NSMutableDictionary()
      threadDict[stateKey] = newCounts
      selectorCounts = newCounts
    }

    let depth = (selectorCounts[selectorKey] as? Int) ?? 0
    selectorCounts[selectorKey] = depth + 1
    return depth == 0
  }

  /// Decrements the recursion depth for that selector on this thread, and cleans up storage when it reaches zero.
  static func exitReentrancyGuard(state: State, selector: Selector) {
    let threadDict = Thread.current.threadDictionary
    let stateKey = NSValue(nonretainedObject: state)
    guard let selectorCounts = threadDict[stateKey] as? NSMutableDictionary else {
      return
    }

    let selectorKey = NSStringFromSelector(selector) as NSString
    let depth = (selectorCounts[selectorKey] as? Int) ?? 1
    if depth <= 1 {
      selectorCounts.removeObject(forKey: selectorKey)
      if selectorCounts.count == 0 {
        threadDict.removeObject(forKey: stateKey)
      }
    } else {
      selectorCounts[selectorKey] = depth - 1
    }
  }

  /// Returns whether the class name is a KVO dynamic subclass name.
  ///
  /// KVO dynamic subclass names usually start with `NSKVONotifying_`. On newer OS versions (observed on macOS 26 and later),
  /// the names for classes with a module-qualified runtime name, such as top-level Swift classes, start with `..` instead,
  /// e.g. `..NSKVONotifying_MyModule.MyClass`.
  ///
  /// The marker is matched anywhere in the name so that a future change to the prefix is still detected. A regular class
  /// would only be misdetected if its name contained the `NSKVONotifying_` marker.
  static func isKVOClassName(_ className: String) -> Bool {
    className.contains(Constants.kvoSubclassMarker)
  }

  /// Resolves the original class if the given class is one of our dynamic subclasses.
  static func resolveOriginalClass(from aClass: AnyClass) -> AnyClass {
    let className = NSStringFromClass(aClass)
    guard className.hasPrefix(Constants.subclassPrefix),
          let superClass = class_getSuperclass(aClass)
    else {
      return aClass
    }
    return superClass
  }

  private static func subclassName(for originalClass: AnyClass) -> String {
    let originalClassName = NSStringFromClass(originalClass)
    if originalClassName.hasPrefix(Constants.subclassPrefix) {
      return originalClassName
    }
    return "\(Constants.subclassPrefix)\(originalClassName)"
  }

  /// Guards the dynamic subclasses and their overrides, which all objects of a class share.
  static let subclassLock = NSLock()

  /// Ensures a dynamic subclass exists and returns it.
  ///
  /// - Important: The caller must hold `subclassLock`. This function does not lock.
  static func ensureSubclass(for originalClass: AnyClass) -> AnyClass {
    let subclassName = subclassName(for: originalClass)
    if let existingClass = NSClassFromString(subclassName) {
      return existingClass
    }

    guard let subclass = objc_allocateClassPair(originalClass, subclassName, 0) else {
      ChouTi.assertFailure("Failed to create subclass for isa swizzling") // impossible as subclass name is derived from original class name, which is guaranteed to be valid.
      return originalClass
    }

    objc_registerClassPair(subclass)
    return subclass
  }

  /// Tracks which subclass/selector pairs have been overridden. Guarded by `subclassLock`.
  static var subclassSelectorOverrides: Set<String> = []

  /// Keeps IMPs alive for dynamically added subclass methods. Guarded by `subclassLock`.
  static var subclassMethodIMPs: [IMP] = []

  /// Overrides the method in the dynamic subclass, if it isn't overridden yet.
  ///
  /// - Important: The caller must hold `subclassLock`. This function does not lock.
  private static func addSubclassOverrideIfNeeded(subclass: AnyClass, originalClass: AnyClass, selector: Selector) {
    let key = "\(NSStringFromClass(subclass))|\(NSStringFromSelector(selector))"

    guard subclassSelectorOverrides.insert(key).inserted else {
      return
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to get original method for subclass override") // impossible
      return
    }

    let originalImplementation = unsafeBitCast(
      class_getMethodImplementation(originalClass, selector),
      to: VoidMethodIMP.self
    )

    let newImplementation: @convention(block) (AnyObject) -> Void = { object in
      let callOriginal = {
        originalImplementation(object, selector)
      }
      invokeHooks(on: object, selector: selector, callOriginal: callOriginal)
    }

    let methodTypeEncoding = method_getTypeEncoding(originalMethod)
    let newIMP = imp_implementationWithBlock(newImplementation)
    class_addMethod(subclass, selector, newIMP, methodTypeEncoding)
    subclassMethodIMPs.append(newIMP)
  }

  /// Restores the original class if this instance is currently using our dynamic subclass.
  static func revertToOriginalClassIfNeeded(object: AnyObject, originalClass: AnyClass?) {
    guard let originalClass else {
      return // impossible
    }

    guard let currentClass = object_getClass(object) else {
      return // impossible
    }

    // safety check: only revert if the current class is our swizzled class
    let subclassName = subclassName(for: originalClass)
    guard NSStringFromClass(currentClass) == subclassName else {
      // The class has been changed (likely by KVO)
      // We should NOT revert to the original class as it would break KVO
      return
    }

    object_setClass(object, originalClass)
  }

  // MARK: - KVO Class Swizzling

  /// KVO class swizzling is a special case where the original class method is swizzled.
  ///
  /// KVO already uses isa-swizzling to add a dynamic subclass to the instance. It's not safe to:
  /// 1. Create a dynamic subclass on top of the KVO dynamic subclass as removing KVO observation will break our class hierarchy.
  /// 2. Swizzle the KVO dynamic subclass method as removing KVO observation will remove the subclass definition.
  ///
  /// Instead, we swizzle the original class method directly, the change will be shared by all instances (KVO or non-KVO).
  /// We use reference counting to track how many instances are using each original method.
  /// When the reference count reaches zero, we restore the original method.

  /// A single lock guarding the entire KVO original-method swizzle transaction.
  ///
  /// All of `swizzledMethodIMPs`, `swizzledMethodOriginalIMPs`, `swizzledMethods`, and `kvoInstanceCallbackCounts`
  /// are guarded by this one lock so that "swizzle + increment" and "decrement + restore" each happen as a single
  /// atomic transaction. Using one lock instead of one per collection closes the TOCTOU window where a concurrent
  /// intercept/cancel on the same class/selector could otherwise double-swizzle, skip a needed swizzle, or restore
  /// the wrong original IMP.
  ///
  /// A caller performing a transaction must hold this lock across the whole unit of work:
  /// - `swizzle` holds it across `swizzleOriginalMethod` + `incrementKVOCallbackCount`.
  /// - `decrementKVOCallbackCount` holds it across the decrement + restore.
  ///
  /// `swizzleOriginalMethod` and `incrementKVOCallbackCount` therefore do not lock internally, they assume it is held.
  static let kvoSwizzleLock = NSLock()

  /// Stores swizzled IMPs to keep them alive for KVO-class method replacement. Guarded by `kvoSwizzleLock`.
  static var swizzledMethodIMPs: [Method?: IMP] = [:]

  /// Stores original IMPs for restoration. Guarded by `kvoSwizzleLock`.
  static var swizzledMethodOriginalIMPs: [Method?: IMP] = [:]

  /// Tracks which original methods are currently swizzled. Guarded by `kvoSwizzleLock`.
  static var swizzledMethods: Set<Method?> = []

  /// Tracks how many KVO instances are using each original method. Guarded by `kvoSwizzleLock`.
  static var kvoInstanceCallbackCounts: [Method?: Int] = [:]

  /// Returns the method that identifies a swizzle.
  ///
  /// Classes that inherit a method share it, so they must share its swizzle too. Otherwise, restoring the method for one
  /// class would remove the swizzle of another.
  static func methodKey(originalClass: AnyClass, selector: Selector) -> Method? {
    class_getInstanceMethod(originalClass, selector)
  }

  /// Swizzles the original class method when KVO has already swizzled the instance.
  ///
  /// - Important: The caller must hold `kvoSwizzleLock` for the whole swizzle + increment transaction. This function
  ///   does not lock, it reads and mutates the swizzle bookkeeping under the caller's lock.
  private static func swizzleOriginalMethod(originalClass: AnyClass, selector: Selector) {
    let key = methodKey(originalClass: originalClass, selector: selector)

    if swizzledMethods.contains(key) {
      return
    }

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to get method for original class swizzling") // impossible
      return
    }

    let originalIMP = method_getImplementation(originalMethod)
    let originalImplementation = unsafeBitCast(originalIMP, to: VoidMethodIMP.self)

    let newImplementation: @convention(block) (AnyObject) -> Void = { object in
      let callOriginal = {
        originalImplementation(object, selector)
      }
      invokeHooks(on: object, selector: selector, callOriginal: callOriginal)
    }

    let newIMP = imp_implementationWithBlock(newImplementation)
    method_setImplementation(originalMethod, newIMP)

    swizzledMethodOriginalIMPs[key] = originalIMP
    swizzledMethodIMPs[key] = newIMP
    swizzledMethods.insert(key)
  }

  /// Increment KVO usage count for an original method.
  ///
  /// - Important: The caller must hold `kvoSwizzleLock`, this runs as part of the swizzle + increment transaction.
  static func incrementKVOCallbackCount(for originalClass: AnyClass, selector: Selector) {
    let key = methodKey(originalClass: originalClass, selector: selector)
    kvoInstanceCallbackCounts[key, default: 0] += 1
  }

  /// Decrement KVO usage count and restore the original method when it reaches zero.
  ///
  /// Acquires `kvoSwizzleLock` for the whole decrement + restore so it is atomic with respect to the
  /// swizzle + increment transaction in `swizzle`.
  static func decrementKVOCallbackCount(for originalClass: AnyClass, selector: Selector) {
    let key = methodKey(originalClass: originalClass, selector: selector)

    kvoSwizzleLock.lock()
    defer {
      kvoSwizzleLock.unlock()
    }

    let count = kvoInstanceCallbackCounts[key, default: 0] - 1
    guard count <= 0 else {
      kvoInstanceCallbackCounts[key] = count
      return
    }
    kvoInstanceCallbackCounts.removeValue(forKey: key)

    guard let originalMethod = class_getInstanceMethod(originalClass, selector) else {
      ChouTi.assertFailure("Failed to get method for restoration") // impossible
      return
    }

    if let originalIMP = swizzledMethodOriginalIMPs[key] {
      method_setImplementation(originalMethod, originalIMP)
    } else {
      ChouTi.assertFailure("Failed to find original IMP for restoration") // impossible
    }

    swizzledMethods.remove(key)
    swizzledMethodIMPs.removeValue(forKey: key)
    swizzledMethodOriginalIMPs.removeValue(forKey: key)
  }

  // MARK: - Method Signature Validation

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
      return false // `method_copyArgumentType` should never return nil for valid Obj-C methods.
    }
    defer {
      free(selfType)
      free(cmdType)
    }

    return String(cString: selfType) == "@" && String(cString: cmdType) == ":"
  }
}
