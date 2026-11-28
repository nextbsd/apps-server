# Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
# SPDX-License-Identifier: BSD-2-Clause
#
# Server.app (E42, nextbsd/nextbsd#654): manages this NextBSD computer and
# every other one Bonjour finds, as root over SSH, through serveradmin(8)
# (nextbsd-userland). Built and shipped like the other desktop apps.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES)
endif
include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = Server
Server_OBJC_FILES = main.m SVController.m SVSections.m SVConnection.m \
	SVBrowser.m SVUI.m
Server_HEADER_FILES = SVController.h SVConnection.h SVBrowser.h SVUI.h
Server_RESOURCE_FILES = Resources/Server.png Resources/server-askpass \
	Resources/Server.help
Server_APPLICATION_ICON = Server.png
Server_OBJCFLAGS = -Wall -Wextra -Wno-unused-parameter -fblocks

# NextBSD's system libraries live in /usr/lib/system: libdns_sd for
# Bonjour.
SYSTEM_LIBDIR = /usr/lib/system
ADDITIONAL_LDFLAGS += -L$(SYSTEM_LIBDIR) -Wl,-rpath,$(SYSTEM_LIBDIR)
Server_GUI_LIBS += -ldns_sd

include $(GNUSTEP_MAKEFILES)/application.make
