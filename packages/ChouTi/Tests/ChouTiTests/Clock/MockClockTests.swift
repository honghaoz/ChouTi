//
//  MockClockTests.swift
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

import ChouTiTest

@testable import ChouTi

class MockClockTests: XCTestCase {

  func test_now() {
    let clock = MockClock(currentTime: 0)
    expect(clock.now()) == 0

    let clock2 = MockClock(currentTime: 1)
    expect(clock2.now()) == 1

    // invalid currentTime
    Assert.setTestAssertionFailureHandler { message, metadata, file, line, column in
      expect(message) == "currentTime must be greater than or equal to 0"
    }

    let clock3 = MockClock(currentTime: -1)
    expect(clock3.now()) == 0

    Assert.resetTestAssertionFailureHandler()
  }

  func test_advanceBy() {
    let clock = MockClock(currentTime: 0)
    expect(clock.now()) == 0

    clock.advance(by: 1)
    expect(clock.now()) == 1

    clock.advance(by: 1)
    expect(clock.now()) == 2

    // invalid seconds
    Assert.setTestAssertionFailureHandler { message, metadata, file, line, column in
      expect(message) == "seconds must be greater than or equal to 0"
    }

    clock.advance(by: -1)
    expect(clock.now()) == 2

    Assert.resetTestAssertionFailureHandler()
  }

  func test_advancTo() {
    let clock = MockClock(currentTime: 0)
    expect(clock.now()) == 0

    clock.advance(to: 1)
    expect(clock.now()) == 1

    // invalid time
    Assert.setTestAssertionFailureHandler { message, metadata, file, line, column in
      expect(message) == "time must be greater than current time"
    }

    clock.advance(to: 0)
    expect(clock.now()) == 1

    Assert.resetTestAssertionFailureHandler()
  }

  func test_delay_executed() {
    let clock = MockClock(currentTime: 0)
    let expectation = XCTestExpectation(description: "delay executed")

    clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      expectation.fulfill()
    }

    expect(clock.test.scheduledTasks.count) == 1
    expect(try clock.test.scheduledTasks.first.unwrap().0) == 1

    clock.advance(by: 1)
    wait(for: [expectation], timeout: 1)

    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_delay_cancelled() {
    let clock = MockClock(currentTime: 0)
    let expectation = XCTestExpectation(description: "delay executed")
    expectation.isInverted = true

    let token = clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      expectation.fulfill()
    }

    token.cancel()
    expect(clock.test.scheduledTasks.count) == 0

    clock.advance(by: 1)
    wait(for: [expectation], timeout: 0.1)
  }

  func test_delay_taskCancelsItself_isFreed() {
    for queue in [DispatchQueue.main, DispatchQueue.make(label: "test")] {
      // given: a task that captures its own token
      let clock = MockClock()
      weak var weakToken: CancellableToken?
      weak var weakCaptured: NSObject?
      var runCount = 0
      autoreleasepool {
        let captured = NSObject()
        weakCaptured = captured
        var token: CancellableToken?
        token = clock.delay(1, queue: queue) {
          runCount += 1
          token?.cancel()
          _ = captured
        }
        weakToken = token

        // when: it runs and cancels itself
        clock.advance(by: 1)
      }

      // then: it ran once, and everything is deallocated
      expect(runCount) == 1
      expect(weakToken).toEventually(beNil()) // another queue can release the task a bit later
      expect(weakCaptured).toEventually(beNil())
    }
  }

  func test_delay_taskCapturesItsToken_isFreed() {
    for isCancelled in [true, false] {
      // given: a task that captures its own token
      weak var weakToken: CancellableToken?
      weak var weakCaptured: NSObject?
      autoreleasepool {
        let clock = MockClock()
        let captured = NSObject()
        weakCaptured = captured
        var token: CancellableToken?
        token = clock.delay(1, queue: .main) {
          token?.cancel()
          _ = captured
        }
        weakToken = token

        // when: it's cancelled, or the clock is released first
        if isCancelled {
          token?.cancel()
        }
      }

      // then: everything is deallocated
      expect(weakToken == nil, "cancelled: \(isCancelled)") == true
      expect(weakCaptured == nil, "cancelled: \(isCancelled)") == true
    }
  }

  func test_delay_taskReleased_schedulesAnotherTask() {
    // given: a task that keeps an object that schedules another task when it's deallocated
    let clock = MockClock()
    var runCount = 0
    let token = autoreleasepool {
      let captured = NSObject()
      captured.onDeallocate {
        clock.delay(1, queue: .main) { runCount += 1 }
      }
      return clock.delay(1, queue: .main) { _ = captured }
    }

    // when: the task is cancelled, and the time passes
    token.cancel()
    clock.advance(by: 1)

    // then: the new task ran
    expect(runCount) == 1
    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_delay_tokenNotKept() {
    // given: a task whose token isn't kept
    let clock = MockClock()
    var runCount = 0
    autoreleasepool {
      _ = clock.delay(1, queue: .main) { runCount += 1 }
    }

    // when: the time passes
    clock.advance(by: 1)

    // then: the task ran
    expect(runCount) == 1
  }

  func test_delay_duplicated_time() {
    let clock = MockClock(currentTime: 0)
    let expectation = XCTestExpectation(description: "delay executed")
    expectation.expectedFulfillmentCount = 2

    var callIndexes: [Int] = []
    clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      callIndexes.append(1)
      expectation.fulfill()
    }

    clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      callIndexes.append(2)
      expectation.fulfill()
    }

    expect(clock.test.scheduledTasks.count) == 2

    clock.advance(by: 1)

    wait(for: [expectation], timeout: 1)
    expect(callIndexes) == [1, 2]

    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_delay_on_queue() {
    let clock = MockClock(currentTime: 0)
    let expectation = XCTestExpectation(description: "delay executed")
    expectation.expectedFulfillmentCount = 3

    var callIndexes: [Int] = []
    clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      callIndexes.append(1)
      expectation.fulfill()
    }

    let queue = DispatchQueue.make(label: "test")

    clock.delay(1, queue: queue) {
      expect(DispatchQueue.currentQueueLabel) == "test"
      callIndexes.append(2)
      expectation.fulfill()
    }

    clock.delay(1, queue: .main) {
      expect(Thread.isMainThread) == true
      callIndexes.append(3)
      expectation.fulfill()
    }

    expect(clock.test.scheduledTasks.count) == 3

    clock.advance(by: 1)

    wait(for: [expectation], timeout: 1)

    expect(callIndexes) == [1, 2, 3]
    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_advanceBy_pastTask_runsTaskAtItsTime() {
    // given: a task due in the middle of a step
    let clock = MockClock(currentTime: 10)
    var taskTimes: [TimeInterval] = []
    clock.delay(1, queue: .main) { taskTimes.append(clock.now()) }

    // when: the step goes past the task's time
    clock.advance(by: 4)

    // then: the task reads its own time, and the clock ends at the end of the step
    expect(taskTimes) == [11]
    expect(clock.now()) == 14
  }

  func test_advanceTo_pastTask_runsTaskAtItsTime() {
    // given: a task due in the middle of a step
    let clock = MockClock(currentTime: 10)
    var taskTimes: [TimeInterval] = []
    clock.delay(1, queue: .main) { taskTimes.append(clock.now()) }

    // when: the step goes past the task's time
    clock.advance(to: 14)

    // then: the task reads its own time, and the clock ends at the end of the step
    expect(taskTimes) == [11]
    expect(clock.now()) == 14
  }

  func test_advance_taskSchedulesTask_runsItAtItsTime() {
    // the times to advance to, which all end at 4
    let steps: [[TimeInterval]] = [
      [4],
      [1, 4],
      [2, 4],
      [1, 2, 3, 4],
    ]

    for times in steps {
      // given: a task that schedules another one, which is due before a task that is already scheduled
      let clock = MockClock()
      var runs: [String] = []
      clock.delay(1, queue: .main) {
        runs.append("first at \(clock.now())")
        clock.delay(2, queue: .main) { runs.append("second at \(clock.now())") }
      }
      clock.delay(4, queue: .main) { runs.append("third at \(clock.now())") }

      // when: the clock moves to the same time in different steps
      for time in times {
        clock.advance(to: time)
      }

      // then: every task runs in order at its own time, however the steps are sliced
      expect(runs, "steps: \(times)") == ["first at 1.0", "second at 3.0", "third at 4.0"]
      expect(clock.test.scheduledTasks.count) == 0
    }
  }

  func test_advance_taskSchedulesTaskAfterStep_keepsItScheduled() {
    // given: a task that schedules another one, due after the step
    let clock = MockClock()
    var taskTimes: [TimeInterval] = []
    clock.delay(1, queue: .main) {
      clock.delay(2, queue: .main) { taskTimes.append(clock.now()) }
    }

    // when: the step ends before the second task's time
    clock.advance(by: 2)

    // then: the second task waits for its time, which counts from the first task's time
    expect(taskTimes) == []
    expect(try clock.test.scheduledTasks.first.unwrap().0) == 3

    // when: a later step goes past it
    clock.advance(by: 2)

    // then: it runs at its time
    expect(taskTimes) == [3]
  }

  func test_advance_negativeDelay_runsTaskAtCurrentTime() {
    // given: a task whose delay is negative
    let clock = MockClock(currentTime: 10)
    var taskTimes: [TimeInterval] = []
    clock.delay(-5, queue: .main) { taskTimes.append(clock.now()) }

    // when: the clock moves
    clock.advance(by: 1)

    // then: the task runs at the time the step starts from, since the time never moves backward
    expect(taskTimes) == [10]
    expect(clock.now()) == 11
  }

  func test_advance_taskCancelsLaterTask_doesNotRunIt() {
    // given: a task that cancels another one, due later in the same step
    let clock = MockClock()
    var didRun = false
    var token: CancellableToken?
    clock.delay(1, queue: .main) { token?.cancel() }
    token = clock.delay(2, queue: .main) { didRun = true }

    // when: the step goes past both
    clock.advance(by: 3)

    // then: the cancelled task doesn't run
    expect(didRun) == false
    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_advance_taskOnAnotherQueue_runsInOrderAtItsTime() {
    // given: tasks that alternate between the main queue and another queue
    let clock = MockClock()
    let queue = DispatchQueue.make(label: "test")
    var runs: [String] = []
    let record = { runs.append("\(DispatchQueue.currentQueueLabel) at \(clock.now()), main thread: \(Thread.isMainThread)") }
    clock.delay(1, queue: queue, block: record)
    clock.delay(2, queue: .main, block: record)
    clock.delay(3, queue: queue, block: record)

    // when: one step goes past all of them
    clock.advance(by: 4)

    // then: each task ran on its own queue, in order and at its own time, before the step ended
    expect(runs) == [
      "test at 1.0, main thread: false",
      "com.apple.main-thread at 2.0, main thread: true",
      "test at 3.0, main thread: false",
    ]
    expect(clock.now()) == 4
    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_advance_taskOnAnotherQueue_changesScheduledTasks() {
    // given: a task on another queue that cancels a later task and schedules a new one
    let clock = MockClock()
    let queue = DispatchQueue.make(label: "test")
    var runs: [String] = []
    let token = clock.delay(2, queue: .main) { runs.append("cancelled at \(clock.now())") }
    clock.delay(1, queue: queue) {
      token.cancel()
      clock.delay(2, queue: queue) { runs.append("new at \(clock.now())") }
    }

    // when: one step goes past all of them
    clock.advance(by: 4)

    // then: the step follows the changes
    expect(runs) == ["new at 3.0"]
    expect(clock.test.scheduledTasks.count) == 0
  }

  func test_advance_fromAnotherQueue() {
    // given: a task for the queue that advances the clock, and one for the main queue
    let clock = MockClock()
    let queue = DispatchQueue.make(label: "test")
    let expectation = XCTestExpectation(description: "the step ended")
    var runs: [String] = []
    clock.delay(1, queue: .main) { runs.append("\(DispatchQueue.currentQueueLabel) at \(clock.now())") }
    clock.delay(2, queue: queue) { runs.append("\(DispatchQueue.currentQueueLabel) at \(clock.now())") }

    // when: the other queue advances the clock while the main queue is free
    queue.async {
      clock.advance(by: 3)
      expectation.fulfill()
    }
    wait(for: [expectation], timeout: 10)

    // then: each task ran on its own queue, in order and at its own time
    expect(runs) == ["com.apple.main-thread at 1.0", "test at 2.0"]
    expect(clock.now()) == 3
  }
}
