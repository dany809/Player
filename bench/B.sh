[ -f "$base/art/cross0.mp4" ] || rm -f "$base/art/clip.mp4"
compile demo && taps "VideoTests/testCrossing VideoTests/testShapes VideoTests/testSideways VideoTests/testSmallAndLargeAgain VideoTests/testPages VideoTests/testStart"
