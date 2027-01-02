Class {
	#name : 'TFFunctionCallTest',
	#superclass : 'TFTestCase',
	#pools : [
		'TFAbiTypes'
	],
	#category : 'UnifiedFFI-Tests-Tests',
	#package : 'UnifiedFFI-Tests',
	#tag : 'Tests'
}

{ #category : 'tests' }
TFFunctionCallTest >> testCallbackAsFunction [

	| callback fun definition returnValue |

	callback := TFCallback
		forCallback: [ :a :b | a + b ]
		parameters: { TFBasicType sint. TFBasicType float }
		returnType: TFBasicType float
		runner: runner.

	definition := TFFunctionDefinition
		parameterTypes: {TFBasicType sint. TFBasicType float.}
		returnType: TFBasicType float.

	fun := TFExternalFunction
		fromAddress: callback getHandle
		definition: definition.

	returnValue := runner invokeFunction: fun withArguments: {1. 2.0}.

	self assert: returnValue equals: 3.0
]

{ #category : 'tests' }
TFFunctionCallTest >> testCallbackInLoop [

	| callback fun returnValue |

	callback := TFCallback
		forCallback: [ :a | a + 1 ]
		parameters: { TFBasicType sint. }
		returnType: TFBasicType sint
		runner: runner.

	fun := TFExternalFunction
		name: 'callbackInALoop'
		moduleName: self libraryPath
		definition: (TFFunctionDefinition
			parameterTypes: {TFBasicType pointer}
			returnType: TFBasicType sint).

	returnValue := runner invokeFunction: fun withArguments: {callback getHandle}.

	self assert: returnValue equals: 42
]

{ #category : 'tests' }
TFFunctionCallTest >> testCallbackInSingleFunction [

	| callback fun returnValue |

	callback := TFCallback
		forCallback: [ :a | a + 1 ]
		parameters: { TFBasicType sint. }
		returnType: TFBasicType sint
		runner: runner.

	fun := TFExternalFunction
		name: 'singleCallToCallback'
		moduleName: self libraryPath
		definition: (TFFunctionDefinition
			parameterTypes: {TFBasicType pointer. TFBasicType sint}
			returnType: TFBasicType sint).

	returnValue := runner invokeFunction: fun withArguments: {callback getHandle. 3}.

	self assert: returnValue equals: 5
]

{ #category : 'tests' }
TFFunctionCallTest >> testCalloutOfASuspendedThenTerminatedProcessKeepsWhatItsCallerHolds [
	"Suspending a process waiting on a callout before terminating it (as the debugger does)
	must not free the task early while the worker is still running the C function, and must
	release the caller's objects once the call ends."

	| waiter reference |
	runner class = TFWorker ifFalse: [ ^ self skip ].

	reference := WeakArray new: 1.
	waiter := [
		| buffer |
		buffer := ByteArray new: 16.
		reference at: 1 put: buffer.
		self longCallout: 1.
		buffer size ] forkAt: Processor activePriority + 1.
	waiter suspend.
	waiter terminate.
	(Delay forMilliseconds: 100) wait.
	Smalltalk garbageCollect.

	self assert: (reference at: 1) isNotNil.
	self assert: self shortCallout equals: 42.
	(Delay forMilliseconds: 100) wait.
	Smalltalk garbageCollect.
	self assert: (reference at: 1) isNil
]

{ #category : 'tests' }
TFFunctionCallTest >> testCalloutOfATerminatedProcessDoesNotEndTheNextOne [
	"A process terminated while it waits for a callout leaves the callout with the worker. The next one
	must wait for its own end, and not be woken by the end of the one that was left."

	| waiter answer duration |
	runner class = TFWorker ifFalse: [ ^ self skip ].

	waiter := [ self longCallout: 1 ] forkAt: Processor activePriority + 1.
	waiter terminate.
	duration := [ answer := self longCallout: 1 ] timeToRun.

	self assert: answer equals: 1.
	"one second for the callout that was left, one for this one"
	self assert: duration >= 1900 milliSeconds
]

{ #category : 'tests' }
TFFunctionCallTest >> testCalloutOfATerminatedProcessKeepsWhatItsCallerHolds [
	"The function of a callout may still write into the caller's memory after the caller is gone."

	| waiter reference |
	runner class = TFWorker ifFalse: [ ^ self skip ].

	reference := WeakArray new: 1.
	waiter := [ | buffer |
		buffer := ByteArray new: 16.
		reference at: 1 put: buffer.
		self longCallout: 1.
		buffer size ] forkAt: Processor activePriority + 1.
	waiter terminate.
	Smalltalk garbageCollect.

	self assert: (reference at: 1) isNotNil.
	"after the callout that was left"
	self assert: self shortCallout equals: 42
]

{ #category : 'tests' }
TFFunctionCallTest >> testCalloutOfATerminatedProcessReleasesAfterSignal [
	"If the worker already signaled the semaphore before the waiter was terminated
	(e.g. while a higher-priority process kept the waiter from resuming), the
	abandoned-task cleanup must still free the task and release the caller's objects."

	| waiter reference done |
	runner class = TFWorker ifFalse: [ ^ self skip ].

	reference := WeakArray new: 1.
	waiter := [
		| buffer |
		buffer := ByteArray new: 16.
		reference at: 1 put: buffer.
		self longCallout: 1.
		buffer size ] fork.
	(Delay forMilliseconds: 100) wait.
	done := Semaphore new.
	[
		| start |
		start := Time millisecondClockValue.
		[ Time millisecondClockValue - start > 1200 ] whileFalse: [ 100 factorial ].
		waiter terminate.
		done signal ] forkAt: Processor activePriority + 1.
	done wait.
	(Delay forMilliseconds: 100) wait.
	Smalltalk garbageCollect.

	self assert: (reference at: 1) isNil
]

{ #category : 'tests' }
TFFunctionCallTest >> testCalloutOfATimedOutProcessKeepsWhatItsCallerHolds [
	"A timeout unwinds via an exception rather than process termination. The task must not be freed
	early while the worker is still running the C function, and must be released once the call ends."

	| reference timedOut |
	runner class = TFWorker ifFalse: [ ^ self skip ].

	reference := WeakArray new: 1.
	timedOut := false.
	[
		| buffer |
		buffer := ByteArray new: 16.
		reference at: 1 put: buffer.
		self longCallout: 1.
		buffer size ]
		valueWithin: 50 milliSeconds
		onTimeout: [ timedOut := true ].

	self assert: timedOut.
	(Delay forMilliseconds: 100) wait.
	Smalltalk garbageCollect.
	self assert: (reference at: 1) isNotNil.

	self assert: self shortCallout equals: 42.
	(Delay forMilliseconds: 100) wait.
	Smalltalk garbageCollect.
	self assert: (reference at: 1) isNil
]

{ #category : 'tests' }
TFFunctionCallTest >> testCallingFunctionWithW64CallingConvention [

	| fun returnValue |

	"This test is only valid in OSX and X86_64, as calling conventions constants are heavily dependant on the OS & Architecture"
	(OSPlatform current isMacOS and: [ Smalltalk vm architectureName = 'x86_64'])
		ifFalse: [ self skip ].

	fun := TFExternalFunction
		name: 'w64Convention'
		moduleName: self libraryPath
		definition: (TFFunctionDefinition
			parameterTypes: {TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint. TFBasicType sint}
			returnType: TFBasicType sint
			abi: DARWIN_X86_64_WIN64).

	returnValue := runner invokeFunction: fun withArguments: (1 to: 10) asArray.

	self assert: returnValue equals: 55
]

{ #category : 'tests' }
TFFunctionCallTest >> testVariadicFunctionWithOneFixedAndTwoOptional [

	| fun return buffer aString |

	fun := TFExternalFunction
		name: 'sprintf'
		moduleName: LibC uniqueInstance ffiLibraryName
		definition: (TFVariadicFunctionDefinition
			parameterTypes: { TFBasicType pointer. TFBasicType pointer.  TFBasicType sint. TFBasicType sint }
			returnType: TFBasicType sint
			fixedArgumentCount: 2).

	buffer := ByteArray new: 50.
	buffer pinInMemory.

	aString := '%d %d' utf8Encoded.
	aString pinInMemory.

	return := runner invokeFunction: fun withArguments: {PointerUtils oopForObject: buffer. PointerUtils oopForObject: aString . 5 . 5}.

	self assert: return equals: 3
]

{ #category : 'tests' }
TFFunctionCallTest >> testWithFloatAndDouble [
	| fun return |

	fun := TFExternalFunction
		name: 'sumAFloatAndADouble'
		moduleName: self libraryPath
		definition: (TFFunctionDefinition
			parameterTypes: { TFBasicType float. TFBasicType double }
			returnType: TFBasicType float).

	return := runner invokeFunction: fun withArguments: #(1.0 2.5).

	self assert: return equals: 3.5
]

{ #category : 'tests' }
TFFunctionCallTest >> testWithTwoInts [

	| fun return |

	fun := TFExternalFunction
		name: 'sumTwoNumbers'
		moduleName: self libraryPath
		definition: (TFFunctionDefinition
			parameterTypes: { TFBasicType sint. TFBasicType sint }
			returnType: TFBasicType sint).

	return := runner invokeFunction: fun withArguments: {3. 2}.

	self assert: return equals: 5
]

{ #category : 'tests' }
TFFunctionCallTest >> testWithoutArguments [

	self assert: self shortCallout equals: 42
]
