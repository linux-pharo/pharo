"
SUnit tests for sockets
"
Class {
	#name : 'TCPSocketTest',
	#superclass : 'TestCase',
	#instVars : [
		'listenerSocket',
		'clientSocket',
		'serverSocket'
	],
	#category : 'Network-Tests-Kernel',
	#package : 'Network-Tests',
	#tag : 'Kernel'
}

{ #category : 'running' }
TCPSocketTest >> expectedFailures [
	"On Linux, a VM that gives connected sockets a linger time makes close wait for the unsent data. Remove this method once the VM used by the tests does not do it any more."

	OSPlatform current isLinux ifFalse: [ ^ super expectedFailures ].
	^ super expectedFailures copyWith: #testCloseDoesNotWaitForUnsentData
]

{ #category : 'setup' }
TCPSocketTest >> listenerAddress [
	^NetNameResolver loopBackAddress
]

{ #category : 'setup' }
TCPSocketTest >> listenerPort [
	^ listenerSocket localPort
]

{ #category : 'running' }
TCPSocketTest >> setUp [
	super setUp.
	listenerSocket := Socket newTCP listenOn: 0 backlogSize: 4 interface: self listenerAddress
]

{ #category : 'running' }
TCPSocketTest >> tearDown [

	listenerSocket ifNotNil:[listenerSocket destroy].
	clientSocket ifNotNil:[clientSocket destroy].
	serverSocket ifNotNil:[serverSocket destroy].
	super tearDown
]

{ #category : 'tests' }
TCPSocketTest >> testClientConnect [
	"Tests a client socket connection"

	clientSocket := Socket newTCP.
	clientSocket connectTo: self listenerAddress port: self listenerPort.
	clientSocket waitForConnectionFor: 2.
	self assert: clientSocket isConnected
]

{ #category : 'tests' }
TCPSocketTest >> testCloseDoesNotWaitForUnsentData [
	"close only starts the closing. It must not wait while the other end does not read: the primitive would stop the whole VM. The data accepted for sending still arrives."

	| chunk sent refusals duration buffer received deadline |
	self testServerAccept.
	chunk := ByteArray new: 65536 withAll: 1.
	sent := 0.
	refusals := 0.
	"Send without reading on the other side until nothing more is accepted."
	[ refusals < 5 and: [ sent < (64 * 1024 * 1024) ] ] whileTrue: [
		| count |
		count := clientSocket sendDone
			         ifTrue: [ clientSocket sendSomeData: chunk ]
			         ifFalse: [ 0 ].
		sent := sent + count.
		count = 0
			ifTrue: [
				refusals := refusals + 1.
				100 milliSeconds wait ]
			ifFalse: [ refusals := 0 ] ].

	duration := [ clientSocket close ] timeToRun.

	buffer := ByteArray new: 65536.
	received := 0.
	deadline := Time millisecondClockValue + 10000.
	[ received < sent and: [ Time millisecondClockValue < deadline ] ] whileTrue: [
		serverSocket dataAvailable
			ifTrue: [ received := received + (serverSocket receiveAvailableDataInto: buffer) ]
			ifFalse: [ 10 milliSeconds wait ] ].
	self assert: received equals: sent.
	self assert: duration < 500 milliSeconds
]

{ #category : 'tests' }
TCPSocketTest >> testDataReceive [
	"Test data transfer and related methods"

	self testDataSending.
	"It can take a tad for the status change to be visible"
	(Delay forMilliseconds: 200) wait.
	self assert: serverSocket dataAvailable.
	self assert: serverSocket receiveData equals: 'Hello World'.
	self deny: serverSocket dataAvailable
]

{ #category : 'tests' }
TCPSocketTest >> testDataSending [
	"Test data transfer and related methods"

	self testServerAccept.
	clientSocket sendData: 'Hello World'.
	clientSocket waitForSendDoneFor: 2.
	self assert: clientSocket sendDone
]

{ #category : 'tests' }
TCPSocketTest >> testLocalAddress [
	"Tests the various localAddress values for sockets"

	self testServerAccept.
	self assert: (SocketAddress fromOldByteAddress: listenerSocket localAddress) equals: self listenerAddress.
	self assert: (SocketAddress fromOldByteAddress: clientSocket localAddress) equals: self listenerAddress.
	self assert: (SocketAddress fromOldByteAddress: serverSocket localAddress) equals: self listenerAddress
]

{ #category : 'tests' }
TCPSocketTest >> testLocalPort [
	"Tests the various localPort values for sockets"

	self testServerAccept.
	self assert: listenerSocket localPort > 0.
	self assert: listenerSocket localPort equals: self listenerPort.
	self assert: clientSocket localPort > 0.
	self assert: serverSocket localPort > 0
]

{ #category : 'tests' }
TCPSocketTest >> testRemoteAddress [
	"Tests the various remoteAddress values for sockets"

	self testServerAccept.
	self assert: listenerSocket remoteAddress equals: #[0 0 0 0].
	self assert: (SocketAddress fromOldByteAddress: clientSocket remoteAddress) equals: self listenerAddress.
	self assert: (SocketAddress fromOldByteAddress: serverSocket remoteAddress) equals: self listenerAddress
]

{ #category : 'tests' }
TCPSocketTest >> testRemotePort [
	"Tests the various remoteAddress values for sockets"

	self testServerAccept.
	self assert: listenerSocket remotePort equals: 0.
	self assert: clientSocket remotePort equals: self listenerPort.
	self assert: serverSocket remotePort > 0
]

{ #category : 'tests' }
TCPSocketTest >> testServerAccept [
	"Tests a server-side accept"

	self testClientConnect.
	serverSocket := listenerSocket waitForAcceptFor: 2.
	self assert: serverSocket isNotNil.
	self assert: serverSocket isConnected
]

{ #category : 'tests' }
TCPSocketTest >> testWaitForSendDoneAnswerStatus [
	"test there is a boolean answer when calling waitForSendDoneFor: (as expected by zinc)"
	| done |

	self testServerAccept.
	clientSocket sendData: 'Hello World'.
	done := clientSocket waitForSendDoneFor: 2.
	self assert: done
]
