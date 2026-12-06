#ifndef VENERA_LINUX_VIDEO_SNIFFER_H_
#define VENERA_LINUX_VIDEO_SNIFFER_H_

#include <flutter_linux/flutter_linux.h>

FlMethodChannel* create_video_sniffer_channel(FlBinaryMessenger* messenger);

#endif
