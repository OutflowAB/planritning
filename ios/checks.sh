#!/bin/zsh
# Every check that needs neither a phone nor a server nor Xcode, one at a time: ios/checks.sh [name …]
# The ones with `room` read RoomPlan's own types, so they are built for the Mac Catalyst that comes with the Mac's tools.
# OFF="glass floors" ios/checks.sh tries a copy of the app where those rows of ScanParts.swift are false, and OFF=all one where all are.
cd ${0:a:h}; A=Ritby.swiftpm; T=$(mktemp -d); trap "rm -rf $T" EXIT; only=("$@"); failed=0
if [[ -n $OFF ]]; then
  cp -R $A $T/app; A=$T/app
  [[ $OFF = all ]] && OFF='[a-zA-Z]+'
  for part in ${=OFF}; do
    grep -qE "static let $part = (true|false)" $A/ScanParts.swift || { echo "ScanParts.swift has no $part"; exit 1 }
    sed -i '' -E "s/static let ($part) = true/static let \\1 = false/" $A/ScanParts.swift
  done
fi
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
queue=($sheet $floors $A/{WebAppClient,RitbyAPI,OfficeAPI,Outbox,Sync,Keychain,PairingLink,Passing}.swift)

check ScanPlanCheck $A/{ScanPlan,MeshSummary}.swift
check HomeModelCheck $A/{ScanPlan,HomeModel,AddressParts}.swift
check SyncCheck $app $queue $A/Plan.swift
check LogoCheck $room $queue $A/OfficeLogo.swift
check PictureCheck $app $A/{PaperCheck,PaperLimits}.swift
check RedrawCheck $app $queue $A/{Plan,KeptPlans,Library,Redraws}.swift SyncCheck/Web.swift
check ScanDraftCheck $app $queue $A/ScanDraft.swift
check ScanWalkCheck $room $queue $join $A/{ScanDraft,ScanEnd,ScanWalk,RoomCaptureScreen,RoomPlanExport,RoomPlanFacts,ScannedStoreys,ScanFiles,HomeInHand,HouseInHand,LivePlan,LivePlanFeed,LivePlanPaper,RitbyStyle,OfficeLogo}.swift
check LivePlanCheck -O -wmo $app $A/{ScanParts,ScanPlan,HomeModel,LivePlan,FloorEdges}.swift
check ScanLimitsCheck $A/{ScanParts,ScanLimits}.swift
check HomeFactsCheck $app $A/{ScanPlan,HomeFacts}.swift
check SheetCheck $app $queue $A/{HomeInHand,ScanEnd}.swift
check FloorsCheck $A/{ScanPlan,HomeModel}.swift $floors
check JoinCheck -O $sheet $join
check HouseCheck $room $queue $join $A/{ScanDraft,ScanEnd,ScanWalk,RoomCaptureScreen,RoomPlanExport,RoomPlanFacts,ScannedStoreys,ScanFiles,HomeInHand,HouseInHand,LivePlan,LivePlanFeed,LivePlanPaper,RitbyStyle,OfficeLogo}.swift ScanWalkCheck/Rooms.swift
exit $failed
