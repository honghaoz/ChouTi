//
//  MockClock.swift
//  ChouTi
//
//  Created by Honghao Zhang on 8/31/24.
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

/// A clock whose time moves only when a test advances it.
///
/// Each scheduled task runs at its own time, as with a real clock, so what a test sees doesn't depend on how it slices
/// its steps:
/// ```
/// let clock = MockClock()
/// clock.delay(1, queue: .main) {
///   clock.now() // 1
///   clock.delay(2, queue: .main) {
///     clock.now() // 3
///   }
/// }
/// clock.advance(by: 4) // runs both tasks
/// clock.now() // 4
/// ```
///
/// - Important: This applies to the tasks for the queue that advances the clock. A task for another queue is dispatched
///   to that queue at its time, and the clock doesn't wait for it, so it can read a later time.
public class MockClock: Clock {

  private var currentTime: TimeInterval = 0
  private var scheduledTasks: [(TimeInterval, ValueCancellableToken<(DispatchWorkItem, DispatchQueue)>)] = []

  /// A temporary storage for tokens to avoid the tasks being cancelled.
  private var tokenStorage: [ObjectIdentifier: ValueCancellableToken<(DispatchWorkItem, DispatchQueue)>] = [:]

  public init(currentTime: TimeInterval = 0) {
    ChouTi.assert(currentTime >= 0, "currentTime must be greater than or equal to 0")
    self.currentTime = max(currentTime, 0)
  }

  public func now() -> TimeInterval {
    return currentTime
  }

  /// Moves the time forward by the given seconds, and runs the tasks that are due on the way, each at its own time.
  ///
  /// - Parameter seconds: The seconds to move by. It should be greater than or equal to 0.
  public func advance(by seconds: TimeInterval) {
    ChouTi.assert(seconds >= 0, "seconds must be greater than or equal to 0")
    executeScheduledTasks(until: currentTime + max(seconds, 0))
  }

  /// Moves the time forward to the given time, and runs the tasks that are due on the way, each at its own time.
  ///
  /// - Parameter time: The time to move to. It should be greater than the current time.
  public func advance(to time: TimeInterval) {
    guard time > currentTime else {
      ChouTi.assertFailure("time must be greater than current time")
      return
    }
    executeScheduledTasks(until: time)
  }

  @discardableResult
  public func delay(_ delay: TimeInterval, queue: DispatchQueue, block: @escaping () -> Void) -> CancellableToken {
    let fireTime = currentTime + delay
    let task = DispatchWorkItem(block: block)
    let token = ValueCancellableToken(value: (task, queue)) { [weak self] token in
      token.value.0.cancel()
      self?.scheduledTasks.removeAll { $0.1 === token }
    }

    let insertionIndex = scheduledTasks.firstIndex(where: { $0.0 > fireTime }) ?? scheduledTasks.endIndex
    scheduledTasks.insert((fireTime, token), at: insertionIndex)

    return token
  }

  /// Moves the time to each due task's time to run it, then to the end time.
  ///
  /// A task that a running task schedules runs too when it's due by the end time.
  private func executeScheduledTasks(until endTime: TimeInterval) {
    while let (fireTime, token) = scheduledTasks.first, fireTime <= endTime {
      scheduledTasks.removeFirst()
      currentTime = max(currentTime, fireTime) // a task with a negative delay is due in the past
      let (task, queue) = token.value

      tokenStorage[ObjectIdentifier(token)] = token // keep the task alive

      queue.asyncIfNeeded { [weak self] in
        task.perform()

        self?.tokenStorage[ObjectIdentifier(token)] = nil
      }
    }

    currentTime = max(currentTime, endTime) // a task can advance the clock past the end time
  }

  // MARK: - Testing

  #if DEBUG

  var test: Test { Test(host: self) }

  class Test {

    private let host: MockClock

    fileprivate init(host: MockClock) {
      ChouTi.assert(Thread.isRunningXCTest, "Test namespace should only be used in test target.")
      self.host = host
    }

    var scheduledTasks: [(TimeInterval, ValueCancellableToken<(DispatchWorkItem, DispatchQueue)>)] {
      host.scheduledTasks
    }

    var tokenStorage: [ObjectIdentifier: ValueCancellableToken<(DispatchWorkItem, DispatchQueue)>] {
      host.tokenStorage
    }
  }

  #endif
}
