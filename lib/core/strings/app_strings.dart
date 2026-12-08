/// Centralized user-facing copy.
///
/// NFR-7 / P4: terminology audit lives here — the app says
/// "Deaf and non-speaking", never "deaf and mute". Reviewing this file
/// reviews the copy policy.
class AppStrings {
  AppStrings._();

  static const appTitle = 'Talkhimik';
  static const appTagline = 'FSL Smart Glove · Bridging silent gestures '
      'to spoken Filipino words';

  // Connection and status (FR-12)
  static const mockGloveName = 'Demo glove';
  static const realGloveName = 'Real glove';
  static const demoTag = 'Demo';
  static const statusBothConnected = 'Both gloves connected';
  static const statusOneConnected = 'One glove connected';
  static const statusConnecting = 'Connecting…';
  static const statusNotConnected = 'Not connected';
  static const connectionDetails = 'Connection details';
  static const uncalibratedBanner = 'Uncalibrated — calibrate now';
  static const connectGloves = 'Connect gloves';
  static const listening = 'Listening';
  static const batteryLeft = 'L';
  static const batteryRight = 'R';
  static const batteryLeftGlove = 'Left glove battery';
  static const batteryRightGlove = 'Right glove battery';
  static const stopListening = 'Stop listening';
  static const startListening = 'Start listening';
  static const mtuTooSmall = 'Glove data link too small (MTU)';
  static const notifyTelemetryFailed =
      'Notifications could not be enabled on the glove';
  // BLE diagnostics (Developer panel, fix B1)
  static const bleDiagnosticsTitle = 'BLE diagnostics';
  static const diagPhase = 'Phase';
  static const diagBond = 'Bond';
  static const diagMtu = 'MTU';
  static const diagChars = 'Characteristics';
  static const diagNotify = 'Notify results';
  static const diagFrames = 'Frames';
  static const diagLastLen = 'Last payload';
  static const diagRejects = 'Rejects';
  static const diagLastError = 'Last error';
  static const diagFreshness = 'Since telemetry';
  static const connectionLost = 'Connection lost — reconnecting…';
  static const connected = 'Connected';
  static const disconnected = 'Not connected';
  static const reconnecting = 'Reconnecting…';
  static const uncalibrated = 'Uncalibrated';
  // Firmware STATUS error codes (Code Reference §5.3)
  static const sensorFault = 'Sensor fault';
  static const captureNotCalibrating = 'Capture not allowed';
  static const unknownCommand = 'Unknown command';
  static const spanReject = 'Redo — too close to flat';
  static const gloveError = 'Glove error';

  /// Banner text for the STATUS error byte — the result of the LAST command
  /// the glove ran (it stays until the next command; config.h StatusError).
  static String gloveErrorDetail(String hand, int code) =>
      '$gloveError ($hand): ${switch (code) {
        1 => 'a capture was sent outside calibration. Start calibration again.',
        2 => 'the glove did not understand a command. Update its firmware.',
        3 => 'a calibration bend was too small. Redo calibration.',
        4 => 'a finger sensor reads out of range. Check its wiring.',
        5 => 'motion sensor not found. Check its wiring.',
        6 => 'the glove moved during motion sensor setup. Redo it, holding still.',
        7 => 'Pose 2 was not straight up. Redo Pose 2.',
        8 => 'Pose 2 was sent before Pose 1. Do Pose 1 first.',
        9 => 'the glove moved during the stillness check. Redo it on a table.',
        10 => 'motion sensor not responding. Check its wiring.',
        _ => 'code $code.',
      }}';
  static const connectGlove = 'Connect glove';
  static const blePermissionDenied =
      'Bluetooth permissions were denied. Allow nearby devices and try '
      'again (C-S1).';
  static const connectFailed =
      'Could not connect to the glove. Check that it is powered on and '
      'nearby.';

  // Live screen (master §6.1)
  static const liveTitle = 'Live';
  static const homeTab = 'Home';
  static const calibrateTab = 'Calibrate';
  static const leftHandLabel = 'L';
  static const rightHandLabel = 'R';
  static const leftHandTitle = 'Left hand';
  static const rightHandTitle = 'Right hand';
  static const handResetView = 'Reset view';
  static String handPoseSemantics(
          {required bool left,
          required List<int> fingers,
          required int roll,
          required int pitch}) =>
      '${left ? leftHandTitle : rightHandTitle}, 3D view. '
      'Thumb ${fingers[0]}°, pointer ${fingers[1]}°, middle ${fingers[2]}°, '
      'ring ${fingers[3]}°, pinky ${fingers[4]}°. '
      'Roll $roll°, pitch $pitch°. Drag to turn.';
  static const freshness = 'Freshness';
  static const stale = 'Stale';
  static const packetLoss = 'Packet loss';
  static const updateRate = 'Update rate';
  static const details = 'Details';
  static const rawAdc = 'Raw ADC';
  static const resistanceOhm = 'Resistance (Ω)';
  static const zeroYaw = 'Zero yaw';
  static const weakSignal = 'Weak signal';
  static const handMismatchWarning = 'Hand mismatch — check glove name';
  static const noFramesYet = 'No frames yet';

  // Demo controls (dev-only)
  static const demoControlsTitle = 'Demo controls (mock glove)';
  static const stopScenario = 'Stop';
  static const emitHigh = 'Emit (high conf)';
  static const emitLow = 'Emit (low conf)';
  static const connect = 'Connect';
  static const disconnect = 'Disconnect';
  static const commandPrefix = 'Send:';

  // Transcript (FR-1, FR-3)
  static const transcriptHeader = 'Transcript';
  static const emptyTranscript =
      'Sign a letter and hold it steady for a moment.\n\n'
      'Recognized signs appear here as text and speech.';
  static const clearTranscript = 'Clear transcript';
  static const muteChip = 'Mute';
  static const muteSpeech = 'Mute speech: signs show as text only';
  static const spellChip = 'Spell';
  static const spellDelayHint =
      'Turn spelling on or off with the Spell button on the home screen.';

  // Reply panel (FR-7)
  static const replyHint = 'Type a reply for the signer…';
  static const sendReply = 'Send reply';
  static const speakReply = 'Speak a reply (Filipino or English)';
  static const speechUnavailable =
      'Speech-to-text is not available on this phone. Install or update the Google app.';

  // Calibration wizard (master §4)
  static const calibrationTitle = 'Calibration';
  static const calibrationPickHand = 'Choose the glove to calibrate';
  static const calibrationStart = 'Start calibration';
  static const calibrationStartShort = 'Start';
  static const calibrationAbort = 'Cancel';
  static const calibrationCapture = 'Capture';
  static const calibrationCapturing = 'Capturing…';
  static const calibrationDone = 'Done';
  static const calibrationSavedTitle = 'Calibration profile saved';
  static const calibrationNoProfile = 'No calibration profile yet.';
  static const calibrationProfileSummary = 'Current profile';
  static String calibrationStepOf(int step) => 'Step $step of 10';
  static const calibrationSpanReject = 'Bend further and try again.';
  static const calibrationWiringWarning = 'Check the wiring on this finger.';
  static const calibrationUnknownCommand = 'The glove did not understand '
      'that command.';
  // Motion sensor (IMU mount) setup — fw 1.3.0
  static const mountTitle = 'Motion sensor setup';
  static const mountIntro = 'Teach the glove how its motion sensor sits on '
      'your hand. Each step takes about 2 seconds — keep the glove still.';
  static const mountRestartNote = 'Changed which hand this glove is set to? '
      'Turn the glove off and on first, or the setup is saved for the '
      'wrong hand.';
  static const mountGyroButton = 'Check stillness sensor';
  static const mountGyroHint = 'Rest the glove on a table.';
  static const mountPose1Button = 'Pose 1';
  static const mountPose1Hint = 'Palm down, back of hand up, fingers '
      'pointing forward, level.';
  static const mountPose2Button = 'Pose 2';
  static const mountPose2Hint = 'Point your fingers straight up.';
  static const mountWorking = 'Hold still…';
  static const mountPose1Ok = 'Pose 1 done. Now do Pose 2.';
  static const mountSaved = 'Motion sensor setup saved.';
  static const mountGyroOk = 'Stillness sensor checked.';
  static const mountNoReply = 'The glove did not answer. Try again.';
  static const mountSendFailed =
      'Could not reach the glove. Check that it is connected and try again.';
  static const mountNeedsNewFirmware =
      'This glove needs a firmware update for motion sensor setup.';
  static const mountSensorNotResponding =
      "The glove's motion sensor is not responding. Check its wiring.";
  static const mountHoldStill =
      'The glove moved. Hold it still and try again.';
  static const mountNotPerpendicular =
      'Point your fingers straight up and redo Pose 2.';
  static const mountPose1First = 'Do Pose 1 first.';
  static const mountGyroMoving =
      'The glove moved. Rest it on a table and try again.';
  static const mountStatusDone = 'Set up';
  static const mountStatusDefault = 'Not set up — using the default';
  static const mountConnectFirst = 'Connect this glove first.';

  static String calibrationFlatPrompt(String finger) =>
      'Hold your $finger flat';
  static String calibrationBendPrompt(String finger) =>
      'Bend your $finger to 90°';

  // People sharing the gloves (Settings → Person)
  static const personSection = 'Person';
  static const personHelp =
      'Pick who is using the gloves. Each person keeps their own finger '
      'calibration and, once trained, their own model. Use an ID or '
      'nickname, not a full name.';
  static const personNone = 'No one added yet. Add a person to calibrate '
      'and record.';
  static const personAddLabel = 'Add a person';
  static const personAddButton = 'Add';
  static const personInvalid =
      'Use 1 to 24 letters, numbers, - or _ (no spaces).';
  static const personExists = 'That name is already in the list.';
  static String personDeleteTitle(String name) => 'Delete $name?';
  static const personDeleteBody = 'Their saved calibration is removed from '
      'this phone. Their recordings are kept.';
  static const personDelete = 'Delete';
  static const personCancel = 'Cancel';
  static String personGloveStatus(String glove, DateTime? savedAt) {
    if (savedAt == null) return '$glove glove: not calibrated yet';
    final days = DateTime.now().difference(savedAt).inDays;
    final ago = switch (days) {
      0 => 'today',
      1 => '1 day ago',
      _ => '$days days ago',
    };
    return '$glove glove: calibrated $ago';
  }

  static String calibratingFor(String name) => 'Calibrating for $name';

  // Record mode (FR-9, master §5)
  static const recordModeTitle = 'Record mode';
  static const recordNeedsParticipant =
      'Pick or add a person in Settings first.';
  static String recordNeedsPersonCalibration(String name) =>
      'Calibrate this glove for $name first, so their recordings use '
      'their own calibration.';
  static const recordNeedsConsent =
      'Consent must be given before data collection (NFR-8).';
  static const recordNeedsCalibration =
      'Calibrate the glove before recording (cal_id 0).';
  static const recordNeedsLabel = 'Tap a bubble to choose what to record.';
  static String recordSensorAtLimit(String finger) =>
      'Rows are being skipped: the $finger sensor reads at its limit, '
      'which usually means a loose or broken wire.';
  static const recordNoNewData =
      'Rows are being skipped: no new readings from the glove. '
      'Check that it is still connected.';
  static String datasetSelected(String label) => 'Selected: $label';
  static const datasetSelectedNone =
      'Nothing selected. Tap a bubble below to choose what to record.';
  static const datasetStartTake = 'Start take';
  static const datasetStopTake = 'Stop take';
  static const recordHandRight = 'Right';
  static const recordHandLeft = 'Left';
  static const recordHandBoth = 'Both';
  static const recordPickHands =
      'Both gloves are on. Pick Right, Left or Both before recording.';
  static const recordHandNotConnected =
      "That glove isn't connected. Connect it or pick another hand.";
  static String datasetUndoTake(String label, int more) =>
      more == 0 ? 'Undo last take ($label)' : 'Undo last take ($label) · $more more';
  static const datasetUndoTitle = 'Remove the last take?';
  static String datasetUndoBody(String label) =>
      'The last "$label" take will be deleted from the dataset. '
      'This cannot be reversed.';
  static const datasetUndoConfirm = 'Remove';
  static const datasetUndoKeep = 'Keep it';
  static const reviewOpen = 'Review recordings';
  static const reviewTitle = 'Review recordings';
  static String reviewFor(String person) =>
      person.isEmpty ? 'Everyone\'s recordings' : 'Recordings of $person';
  static const reviewHelp =
      'Each take is checked before training. Green is good, yellow is worth '
      'a look, red will likely confuse the model. Left-out takes stay on '
      'the phone but are not trained on.';
  static const reviewNoData =
      'No finished recordings for this glove yet. Record some takes first.';
  static String reviewSummary(int good, int check, int bad) =>
      '$good good · $check to check · $bad bad';
  static String reviewMeanConfidence(int pct) => 'Average confidence $pct%';
  static const reviewAutoClean = 'Leave out bad takes';
  static const reviewAutoCleanTitle = 'Leave out every bad take?';
  static String reviewAutoCleanBody(int takes, int before, int after) =>
      '$takes takes will be left out of training. Average confidence goes '
      'from $before% to $after%. You can put any of them back later.';
  static const reviewAutoCleanNothing = 'No bad takes to leave out.';
  static const reviewConfirm = 'Leave out';
  static const reviewCancel = 'Cancel';
  static String reviewWordLine(int good, int used, int total) =>
      used == total
          ? '$good of $total takes good'
          : '$good of $used takes good · ${total - used} left out';
  static String reviewNeedMore(int n) => 'Record $n more takes';
  static String reviewLooksLike(String word) => 'Closest word: $word';
  static String reviewVeryClose(String word) =>
      'Almost the same as $word to the glove: they may get mixed up';
  static const reviewMoving = 'Moving sign';
  static String reviewTake(int id, int rows) => 'Take $id · $rows rows';
  static String reviewSure(int pct) => '$pct% sure';
  static String reviewLooksLikeOther(String word) => 'Looks like $word';
  static const reviewUnsure = 'Not clearly this word';
  static const reviewShapeOff = 'Finger shape far from the usual';
  static const reviewWristOff = 'Wrist angle far from the usual';
  static const reviewWobbly = 'Fingers moved during the take';
  static const reviewDropouts = 'Frames missing (loose wire or weak link)';
  static const reviewTooShort = 'Too short';
  static const reviewOtherCalibration = 'Recorded with another calibration';
  static const reviewLeftOut = 'Left out';
  static const reviewTrimmed = 'Edges trimmed';
  static const reviewExclude = 'Leave out of training';
  static const reviewInclude = 'Use for training again';
  static const reviewTrim = 'Trim first and last row';
  static const reviewDelete = 'Delete take';
  static const reviewDeleteTitle = 'Delete this take?';
  static const reviewDeleteBody =
      'Its rows are removed from the recording. This cannot be reversed. '
      'Leaving it out instead keeps it.';
  static const reviewDeleteConfirm = 'Delete';
  static String reviewSelected(int n) => '$n selected';
  static const reviewSelectHint = 'Long-press a take to select several.';
  static const reviewOtherGloveMissing =
      'other glove missing for part of it';
  static const reviewClearSelection = 'Clear selection';
  static String reviewDeleteManyTitle(int n) =>
      n == 1 ? 'Delete this take?' : 'Delete $n takes?';
  static const datasetResetAll = 'Delete all recordings';
  static const datasetResetTitle = 'Delete all recordings?';
  static const datasetResetBody =
      'Every recording on this phone will be deleted and all counts '
      'go back to 0. Share them first if you want a copy. '
      'This cannot be reversed.';
  static const datasetResetConfirm = 'Delete all';
  static String datasetResetOf(String name) => "Delete all of $name's recordings";
  static String datasetResetOfTitle(String name) =>
      "Delete all of $name's recordings?";
  static String datasetResetOfBody(String name) =>
      "Every recording tagged $name on this phone will be deleted. Other "
      "people's recordings stay. Share them first if you want a copy. "
      'This cannot be reversed.';
  static const datasetRecording = 'Recording';
  static const datasetSessions = 'Dataset sessions';
  static const datasetShare = 'Share';
  static const datasetDelete = 'Delete';
  static const datasetRows = 'rows';
  static const datasetDropped = 'dropped';
  static const recordStart = 'Start recording';
  static const recordAbort = 'Abort';

  // Dataset coverage + share-all (C2)
  static const coverageTitle = 'Dataset coverage';
  static const coverageShowFor = 'Show takes of';
  static const coverageEveryone = 'Everyone';
  static const coverageHint =
      'Record each letter 10+ times; move your hand a little between '
      'takes; record REST so the app knows when you are not signing.';
  static const sectionLetters = 'Letters';
  static const sectionStill = 'Words and phrases (still)';
  static const sectionMovement = 'Words and phrases (movement)';
  static const sectionErrors = 'Error moves';
  static const sectionStillEmpty =
      'No words here. Press and hold a word below to move it here.';
  static const sectionMovementHint =
      'Record the whole movement, then pause half a second. '
      'Press and hold a word to move it to the still section.';
  static const sectionErrorsHint =
      'Wrong versions of each word, like starting too low or moving '
      'backwards. These only test the app; it never learns from them.';
  static String wrongMove(String word) => 'Wrong $word';
  static const randomMoves = 'Random moves';
  static String moveWordTitle(String filipino, String english) =>
      '$filipino ($english)';
  static const moveWordBody = 'Which section does this word belong in?';
  static const deleteWord = 'Delete word';
  static const deleteWordNote =
      'Deleting a word keeps its recordings. Add it again to bring it back.';
  static const addWord = 'Add a word';
  static const addWordFilipino = 'Filipino (spoken)';
  static const addWordEnglish = 'English';
  static const addWordNote =
      'The glove recognizes a new word only after you record it and install '
      'a newly trained model.';
  static const addWordCancel = 'Cancel';
  static const addWordConfirm = 'Add';
  static const addWordBothTexts = 'Fill in both the Filipino and English.';
  static const addWordUnderscore = 'A word cannot start with "_".';
  static const addWordExists = 'This word is already in the list.';
  static const moveWordStill = 'Still';
  static const moveWordMovement = 'Movement';
  static const coverageNeedsData = 'needs data';
  static const coverageOk = 'ok';
  static const coverageGood = 'good';
  static const shareAll = 'Share all for training';
  static String shareAllOf(String name) => "Share $name's recordings";
  static String shareAllFailed(Object e) => "Couldn't share: $e";
  static const sessionLogsTile = 'Session logs';
  static const sessionLogsTileSubtitle =
      'Every spoken word with its response time (ms), to share as a CSV';
  static const shareAllNoData =
      'No recorded data yet — record some takes first.';
  // On-phone training
  static const trainTitle = 'Train on this phone';
  static String trainHint(String person) =>
      'Builds the recognition model from the recordings on this phone '
      '(${person.isEmpty ? 'everyone' : person}). Takes a few seconds; '
      'new words work right after.';
  static const trainButton = 'Train model';
  static const trainRunning = 'Training…';
  static const trainUseBuiltIn = 'Use built-in model';
  static const trainUsingPhone = 'Using the model trained on this phone.';
  static String trainResult(String what, int signs, String list, int pct,
          double floor, bool optimistic) =>
      '$what: $signs signs ($list) · test accuracy $pct%'
      '${optimistic ? ' (one sitting: optimistic)' : ''} · floor '
      '${floor.toStringAsFixed(2)}';
  static const trainOneHand = 'One-hand model';
  static const trainLeft = 'Left glove';
  static const trainRight = 'Right glove';
  static String trainHandSkipped(String glove) =>
      '$glove model not trained: it needs 2 or more words (rest counts) '
      'with 5 or more takes each from that glove.';
  static const trainTwoHand = 'Two-hand model';
  static String trainTwoHandSkipped(Map<String, int> found) =>
      'Two-hand model not trained: it needs 2 or more words (rest counts) '
      'with 5 or more Both takes each. Found: '
      '${[for (final e in found.entries) '${e.key} ${e.value}'].join(', ')}.';
  static String coverageSummary(int ready, int targets, int takes,
          int restTakes) =>
      '$ready of $targets letters ready · $takes takes · '
      '$restTakes REST takes';

  // Phone-side recognition (C1)
  static const recognitionSection = 'Recognition';
  static const recognitionSigningHand = 'Signing hand';
  static const recognitionSigningHandSubtitle =
      'Which glove the phone reads signs from. Both: only the words '
      'recorded with both gloves.';
  static const signingHandAuto = 'Auto';
  static const signingHandLeft = 'Left';
  static const signingHandRight = 'Right';
  static const signingHandBoth = 'Both';
  static String signingHandChip(String hand) => 'Hand: $hand';
  static const phoneRecognitionToggle = 'Phone recognition';
  static const phoneRecognitionToggleSubtitle =
      'Recognize signs on the phone until the glove sends its own results.';
  static const recogDebugTitle = 'Recognition debug';
  static const recogDebugStandInNote =
      'Stand-in rules — replaced by the trained model later.';
  static const recogDebugClassifier = 'Classifier';
  static const recogDebugModelVersion = 'Model version';
  static const recogDebugTrainedOn = 'Trained on';
  static const recogDebugActiveHand = 'Hand';
  static const recogDebugRawClass = 'Raw class';
  static const recogDebugRawLabel = 'Raw letter';
  static const recogDebugConfidence = 'Confidence';
  static const recogDebugTop3 = 'Top 3';
  static const recogDebugVotes = 'Votes';
  static const recogDebugGate = 'Blocked by';
  static const recogDebugLastEmitted = 'Last emitted';
  static const recogDebugInactive =
      'Recognition is off (mock mode or developer toggle).';
  static const recogDebugPaused =
      'Paused — the glove is sending its own results.';
  static const recogDebugNoHand = 'No signing hand connected.';
  static const gateUncalibrated = 'uncalibrated';
  static const gateStale = 'stale';
  static const gateInvalidFinger = 'invalid finger';
  static const gateReleased = 'released';

  // Spelling mode (letters build one word, sent after a pause)
  static const spellSection = 'Spelling';
  static const spellToggle = 'Spell words (group letters)';
  static const spellToggleSubtitle =
      'Signed letters build one word in a bubble, then send after a pause.';
  static String spellDelayLabel(int ms) =>
      'Send after ${(ms / 1000).toStringAsFixed(1)} s without a new letter';
  static const draftSend = 'Send now';
  static const draftDelete = 'Delete last letter';
  static const draftDiscard = 'Discard word';
  static const draftSending = 'Sending soon…';
  static String draftSemantics(String word) => 'Spelling: $word';

  // Guide language (Settings) — the guide text itself is in [GuideText].
  static const guideLanguageSection = 'Guide language';
  static const guideLanguageHelp =
      'Language of the Get started guide and the calibration tips.';
  static const guideLanguageEnglish = 'English';
  static const guideLanguageFilipino = 'Filipino';
}

/// One step of the Get started tour.
typedef TourText = ({String title, String body});

/// Get started tour + calibration tips, in the guide language chosen in
/// Settings ('en' | 'fil'). Plain words, one idea per line, no jargon:
/// the readers are first-time, non-technical users.
class GuideText {
  const GuideText._({
    required this.helpTooltip,
    required this.next,
    required this.back,
    required this.skip,
    required this.done,
    required this.stepOf,
    required this.welcome,
    required this.charge,
    required this.connect,
    required this.status,
    required this.settings,
    required this.calibrate,
    required this.transcript,
    required this.help,
    required this.doThis,
    required this.yourHand,
    required this.replay,
    required this.tipStart,
    required this.tipFlat,
    required this.tipBend,
    required this.tipBendMore,
    required this.tipStill,
    required this.tipPose1,
    required this.tipPose2,
    required this.demoSemantics,
    required this.captureReady,
    required this.captureNotReady,
  });

  static GuideText of(String language) => language == 'fil' ? fil : en;

  final String helpTooltip;
  final String next;
  final String back;
  final String skip;
  final String done;
  final String Function(int step, int total) stepOf;

  final TourText welcome;
  final TourText charge;
  final TourText connect;
  final TourText status;
  final TourText settings;
  final TourText calibrate;
  final TourText transcript;
  final TourText help;

  final String doThis;
  final String yourHand;
  final String replay;
  final String tipStart;
  final String tipFlat;
  final String tipBend;
  final String tipBendMore;
  final String tipStill;
  final String tipPose1;
  final String tipPose2;
  final String Function(String tip) demoSemantics;
  final String captureReady;
  final String captureNotReady;

  static final en = GuideText._(
    helpTooltip: 'Get started guide',
    next: 'Next',
    back: 'Back',
    skip: 'Skip',
    done: 'Done',
    stepOf: (step, total) => '$step of $total',
    welcome: (
      title: 'Welcome to Talkhimik',
      body: 'Talkhimik turns your signs into words you can read and hear. '
          'This short tour shows you where everything is.',
    ),
    charge: (
      title: 'Charge and switch on',
      body: 'Charge each glove with a USB-C cable. '
          'Then slide its switch to ON.',
    ),
    connect: (
      title: 'Connect the gloves',
      body: 'Turn on Bluetooth on your phone, then tap this button. '
          'If the phone asks for permission, tap Allow.',
    ),
    status: (
      title: 'Check the connection',
      body: 'This shows if the gloves are connected. '
          'Wait until it says connected.',
    ),
    settings: (
      title: 'Who is signing?',
      body: 'Tap here, then choose your name under Person. '
          'You can also change the guide language here.',
    ),
    calibrate: (
      title: 'Calibrate each glove',
      body: 'Tap Calibrate. Copy the demo hand step by step, '
          'so the glove learns your hand.',
    ),
    transcript: (
      title: 'Sign and listen',
      body: 'Make a sign and hold it. The word appears here, '
          'and the phone says it out loud.',
    ),
    help: (
      title: 'Need help again?',
      body: 'Tap ? at any time to see this guide again.',
    ),
    doThis: 'Do this',
    yourHand: 'Your hand',
    replay: 'Replay',
    tipStart: 'Put the glove on. Rest your hand flat on the table.',
    tipFlat: 'Keep this finger straight. Hand flat on the table.',
    tipBend: 'Bend only this finger down, like an L. Hold it.',
    tipBendMore: 'Bend it more, all the way down.',
    tipStill: 'Put the glove on a table and do not touch it.',
    tipPose1: 'Palm down, fingers pointing forward. Hold still.',
    tipPose2: 'Point your fingers straight up. Hold still.',
    demoSemantics: (tip) => 'Demonstration: $tip',
    captureReady: 'Ready to capture',
    captureNotReady: 'Hold still to get ready',
  );

  // shortcut: Filipino wording written by the developer, not yet checked
  // by a native speaker / FSL teacher — have it reviewed before the UAT.
  static final fil = GuideText._(
    helpTooltip: 'Gabay sa pagsisimula',
    next: 'Susunod',
    back: 'Bumalik',
    skip: 'Laktawan',
    done: 'Tapos na',
    stepOf: (step, total) => '$step sa $total',
    welcome: (
      title: 'Maligayang pagdating sa Talkhimik',
      body: 'Ginagawang salita ng Talkhimik ang iyong mga senyas, na '
          'mababasa at maririnig. Ipapakita ng maikling gabay na ito kung '
          'nasaan ang lahat.',
    ),
    charge: (
      title: 'I-charge at buksan',
      body: 'I-charge ang bawat guwantes gamit ang USB-C cable. '
          'Pagkatapos, ilipat ang switch nito sa ON.',
    ),
    connect: (
      title: 'Ikonekta ang mga guwantes',
      body: 'Buksan ang Bluetooth ng telepono, saka pindutin ang button na '
          'ito. Kapag humingi ng pahintulot ang telepono, pindutin ang Allow.',
    ),
    status: (
      title: 'Tingnan ang koneksyon',
      body: 'Makikita rito kung nakakonekta ang mga guwantes. '
          'Hintaying lumabas ang "connected".',
    ),
    settings: (
      title: 'Sino ang nagsesenyas?',
      body: 'Pindutin dito, saka piliin ang iyong pangalan sa Person. '
          'Dito mo rin mapapalitan ang wika ng gabay.',
    ),
    calibrate: (
      title: 'I-calibrate ang bawat guwantes',
      body: 'Pindutin ang Calibrate. Gayahin ang halimbawang '
          'kamay bawat hakbang, para matutunan ng guwantes ang iyong kamay.',
    ),
    transcript: (
      title: 'Magsenyas at makinig',
      body: 'Gumawa ng senyas at hawakan ito. Lalabas dito ang salita, '
          'at sasabihin ito ng telepono.',
    ),
    help: (
      title: 'Kailangan ng tulong muli?',
      body: 'Pindutin ang ? anumang oras para makita muli ang gabay na ito.',
    ),
    doThis: 'Gawin ito',
    yourHand: 'Ang kamay mo',
    replay: 'Ulitin',
    tipStart: 'Isuot ang guwantes. Ilapat ang kamay sa mesa.',
    tipFlat: 'Tuwid ang daliring ito. Nakalapat ang kamay sa mesa.',
    tipBend: 'Ibaluktot pababa ang daliring ito, parang L. Hawakan.',
    tipBendMore: 'Ibaluktot pa, hanggang sa dulo.',
    tipStill: 'Ilapag ang guwantes sa mesa at huwag itong galawin.',
    tipPose1: 'Nakataob ang palad, nakaturo pasulong ang mga daliri. '
        'Huwag gumalaw.',
    tipPose2: 'Itaas nang tuwid ang mga daliri. Huwag gumalaw.',
    demoSemantics: (tip) => 'Halimbawa: $tip',
    captureReady: 'Handa nang i-capture',
    captureNotReady: 'Huwag gumalaw para maging handa',
  );
}
