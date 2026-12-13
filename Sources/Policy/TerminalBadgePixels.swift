// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalBadgePixels {
    static let dimension = 14
    let rows: [Substring]

    private init(_ grid: String) {
        rows = grid.split(separator: "\n")
    }

    static let needsInput = Self(
        """
        ..##......##..
        ..###....###..
        ..###....###..
        .############.
        .####....####.
        ####..##..####
        ########..####
        #######..#####
        ######..######
        ##############
        .#####..#####.
        ..##########..
        ..###.........
        ..#...........
        """)

    static let resultReady = Self(
        """
        ..............
        ..##########..
        ..##......##..
        ..##########..
        ..##....####..
        #..########..#
        ##..######..##
        ###..####..###
        ####..##..####
        #####....#####
        ######..######
        ##############
        .############.
        ..............
        """)
}
