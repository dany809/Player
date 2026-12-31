[ -f "$base/art/cross0.mp4" ] || rm -f "$base/art/clip.mp4"
compile demo && taps "VideoTests/testAudioAndVideo VideoTests/testCrossing VideoTests/testAwayAndBack VideoTests/testCrossingWithALatePicture VideoTests/testNextAndPrevious VideoTests/testStart VideoTests/testShapes VideoTests/testSmallAndLargeAgain VideoTests/testSideways VideoTests/testPages"
