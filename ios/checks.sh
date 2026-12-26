#!/bin/zsh
# Every check that needs neither a phone nor a server nor Xcode, one at a time: ios/checks.sh [name …]
# The ones with `room` read RoomPlan's own types, so they are built for the Mac Catalyst that comes with the Mac's tools.
cd ${0:a:h}; A=Ritby.swiftpm; T=$(mktemp -d); trap "rm -rf $T" EXIT; only=("$@"); failed=0
check() {
  local name=$1; shift
  (( $#only )) && [[ ${only[(ie)$name]} -gt $#only ]] && return
  xcrun swiftc -swift-version 6 "$@" $name/*.swift -o $T/$name 2>&1 | grep -E "error" -A6
  $T/$name $T/${name}Disk && return
  echo "FAILED: $name"; failed=1
}
app=(-default-isolation MainActor)
sdk=$(xcrun --show-sdk-path)
room=($app -parse-as-library -target arm64-apple-ios17.0-macabi -sdk $sdk -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks
  -I $sdk/System/iOSSupport/usr/lib/swift -L $sdk/System/iOSSupport/usr/lib/swift)
sheet=($A/{ScanParts,ScanPlan,HomeModel,HomeFacts,FloorEdges,HalfFloor,WalledRooms,SheetPlan,UnseenWalls,Balconies,WalkedOut,SheetOnPage}.swift)
floors=($A/{House,Storeys,FloorTurn}.swift)
join=($A/{ScanJoin,ScanJoinMerge,SheetJoin}.swift)
queue=($sheet $floors $A/{WebAppClient,RitbyAPI,OfficeAPI,Outbox,Sync,Keychain,PairingLink}.swift)

check ScanPlanCheck $A/{ScanPlan,MeshSummary}.swift
check HomeModelCheck $A/{ScanPlan,HomeModel,AddressParts}.swift
check SyncCheck $app $queue $A/Plan.swift
check LogoCheck $room $queue $A/OfficeLogo.swift
check ScanDraftCheck $app $queue $A/ScanDraft.swift
check ScanWalkCheck $room $queue $join $A/{ScanDraft,ScanEnd,ScanWalk,RoomCaptureScreen,RoomPlanExport,RoomPlanFacts,ScannedStoreys,ScanFiles,HomeInHand,HouseInHand,LivePlan,LivePlanFeed,LivePlanPaper,RitbyStyle,OfficeLogo}.swift
check LivePlanCheck -O -wmo $app $A/{ScanPlan,HomeModel,LivePlan,FloorEdges}.swift
check ScanLimitsCheck $A/ScanLimits.swift
check HomeFactsCheck $app $A/{ScanPlan,HomeFacts}.swift
check SheetCheck $app $queue $A/{HomeInHand,ScanEnd}.swift
check FloorsCheck $A/{ScanPlan,HomeModel}.swift $floors
check JoinCheck -O $sheet $join
check HouseCheck $room $queue $join $A/{ScanDraft,ScanEnd,ScanWalk,RoomCaptureScreen,RoomPlanExport,RoomPlanFacts,ScannedStoreys,ScanFiles,HomeInHand,HouseInHand,LivePlan,LivePlanFeed,LivePlanPaper,RitbyStyle,OfficeLogo}.swift ScanWalkCheck/Rooms.swift
exit $failed
