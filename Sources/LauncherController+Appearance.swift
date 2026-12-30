import AppKit

extension Launcher {
    func configurePanel() {
        panel.handleKey = { [weak self] event in self?.handlePanelKey(event) ?? false }
        panel.handleFlagsChanged = { [weak self] event in self?.handleFlagsChanged(event) }
        panel.onCloseRequest = { [weak self] in self?.dismiss() }
        panel.autorecalculatesKeyViewLoop = true
        panel.title = "Psst"
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.isMovable = true

        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true
        panel.contentView = backdrop

        surface.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            surface.topAnchor.constraint(equalTo: backdrop.topAnchor),
            surface.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])

        // Top unified search bar
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.translatesAutoresizingMaskIntoConstraints = false

        search.placeholderString = "Search apps…"
        search.setAccessibilityLabel("Search apps")
        search.delegate = self
        search.isBezeled = false
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.lineBreakMode = .byTruncatingTail
        search.translatesAutoresizingMaskIntoConstraints = false

        clearButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear search")
        clearButton.isBordered = false
        clearButton.target = self
        clearButton.action = #selector(clearSearch)
        clearButton.setAccessibilityLabel("Clear search")
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.isHidden = true

        clipboardPill.target = self
        clipboardPill.action = #selector(toggleClipboardFromPill)
        clipboardPill.toolTip = "Clipboard History (\(LauncherShortcut.clipboard.displayName))"
        clipboardPill.setAccessibilityLabel("Clipboard History")
        clipboardPill.translatesAutoresizingMaskIntoConstraints = false

        peekBadge.target = self
        peekBadge.action = #selector(showSettings)
        peekBadge.translatesAutoresizingMaskIntoConstraints = false

        for view in [clearButton, clipboardPill, peekBadge] as [NSView] {
            trailingSearchStack.addArrangedSubview(view)
        }
        trailingSearchStack.orientation = .horizontal
        trailingSearchStack.alignment = .centerY
        trailingSearchStack.spacing = 8
        trailingSearchStack.translatesAutoresizingMaskIntoConstraints = false

        searchHeader.translatesAutoresizingMaskIntoConstraints = false
        searchHeader.addSubview(searchIcon)
        searchHeader.addSubview(search)
        searchHeader.addSubview(trailingSearchStack)
        NSLayoutConstraint.activate([
            headerHeight,
            searchLeading,
            searchIcon.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            searchIconWidth,
            search.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            search.trailingAnchor.constraint(equalTo: trailingSearchStack.leadingAnchor, constant: -10),
            search.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            trailingSearchStack.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            searchTrailing,
            clearButton.widthAnchor.constraint(equalToConstant: 20),
            clearButton.heightAnchor.constraint(equalToConstant: 20),
            peekWidth,
            peekHeight
        ])

        // Quiet section header
        sectionHeader.translatesAutoresizingMaskIntoConstraints = false
        sectionLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        sectionHeader.addSubview(sectionLabel)
        NSLayoutConstraint.activate([
            sectionHeight,
            sectionLeading,
            sectionLabel.bottomAnchor.constraint(equalTo: sectionHeader.bottomAnchor, constant: -2)
        ])

        // Results table
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App"))
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        table.wantsLayer = true
        table.setAccessibilityLabel("Applications")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        // Clicking a row must leave typing in the search field.
        table.refusesFirstResponder = true
        selectionPill.isHidden = true
        table.addSubview(selectionPill, positioned: .below, relativeTo: nil)

        scroll.documentView = table
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(resultScrollBoundsChanged),
            name: NSView.boundsDidChangeNotification, object: scroll.contentView
        )
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        emptyMessage.translatesAutoresizingMaskIntoConstraints = false
        emptyMessage.font = .systemFont(ofSize: 13, weight: .medium)
        clipboardPreview.translatesAutoresizingMaskIntoConstraints = false
        resultArea.translatesAutoresizingMaskIntoConstraints = false
        resultArea.addSubview(scroll)
        resultArea.addSubview(clipboardPreview)
        resultArea.addSubview(emptyMessage)
        NSLayoutConstraint.activate([
            scrollLeading,
            scrollTrailing,
            scrollTop,
            scrollBottom,
            clipboardPreview.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            clipboardPreview.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            clipboardPreview.topAnchor.constraint(equalTo: scroll.topAnchor),
            clipboardPreview.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            emptyMessage.centerXAnchor.constraint(equalTo: resultArea.centerXAnchor),
            emptyMessage.centerYAnchor.constraint(equalTo: resultArea.centerYAnchor)
        ])

        // Sculpted footer bar with tactile keycaps
        for label in [navigateLabel, closeLabel, expandLabel, firstLaunchPrefix, firstLaunchSuffix, statusMessage] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.lineBreakMode = .byTruncatingTail
        }
        statusMessage.isHidden = true
        firstLaunchKey.isAccent = true

        navGroup.orientation = .horizontal
        navGroup.alignment = .centerY
        navGroup.spacing = 6
        navGroup.addArrangedSubview(navigateKey)
        navGroup.addArrangedSubview(navigateLabel)

        firstLaunchHintGroup.orientation = .horizontal
        firstLaunchHintGroup.alignment = .centerY
        firstLaunchHintGroup.spacing = 5
        firstLaunchHintGroup.addArrangedSubview(firstLaunchPrefix)
        firstLaunchHintGroup.addArrangedSubview(firstLaunchKey)
        firstLaunchHintGroup.addArrangedSubview(firstLaunchSuffix)
        firstLaunchHintGroup.isHidden = true

        closeGroup.orientation = .horizontal
        closeGroup.alignment = .centerY
        closeGroup.spacing = 6
        closeGroup.addArrangedSubview(closeKey)
        closeGroup.addArrangedSubview(closeLabel)

        expandGroup.orientation = .horizontal
        expandGroup.alignment = .centerY
        expandGroup.spacing = 6
        expandGroup.addArrangedSubview(expandKey)
        expandGroup.addArrangedSubview(expandLabel)
        expandGroup.isHidden = true

        hintStack.orientation = .horizontal
        hintStack.alignment = .centerY
        hintStack.spacing = 14
        hintStack.addArrangedSubview(firstLaunchHintGroup)
        hintStack.addArrangedSubview(expandGroup)
        hintStack.addArrangedSubview(navGroup)
        hintStack.addArrangedSubview(closeGroup)
        hintStack.addArrangedSubview(statusMessage)
        hintStack.translatesAutoresizingMaskIntoConstraints = false

        openTrigger.target = self
        openTrigger.action = #selector(openSelectionFromTrigger)
        openTrigger.translatesAutoresizingMaskIntoConstraints = false

        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(hintStack)
        footer.addSubview(openTrigger)
        NSLayoutConstraint.activate([
            footerHeight,
            footerLeading,
            hintStack.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            hintStack.trailingAnchor.constraint(lessThanOrEqualTo: openTrigger.leadingAnchor, constant: -14),
            footerTrailing,
            openTrigger.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        for view in [searchHeader, headerDivider, sectionHeader, resultArea, footerDivider, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchHeader.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            searchHeader.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            searchHeader.topAnchor.constraint(equalTo: surface.topAnchor),

            headerDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            headerDivider.topAnchor.constraint(equalTo: searchHeader.bottomAnchor),

            sectionHeader.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            sectionHeader.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            sectionHeader.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),

            resultArea.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            resultArea.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            resultArea.topAnchor.constraint(equalTo: sectionHeader.bottomAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            footerDivider.topAnchor.constraint(equalTo: resultArea.bottomAnchor),

            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            footer.topAnchor.constraint(equalTo: footerDivider.bottomAnchor),
            footer.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
        ])

        applyAppearance()
    }

    func setAppearance(_ selection: LauncherAppearance) {
        guard selection != appearance else { return }
        let layoutChanged = selection.layout != appearance.layout
        let themeChanged = selection.theme != appearance.theme
        let slideChanged = selection.animateSelection != appearance.animateSelection
        appearance = selection
        selection.save(to: .psst)
        applyAppearance()
        if settingsLoaded, settings.isVisible, !panel.isVisible {
            showSettingsPreview()
            return
        }
        if panel.isVisible {
            if layoutChanged {
                updateResults()
                if previewingFromSettings { positionPreviewNextToSettings() }
            } else if themeChanged || slideChanged {
                redrawRows()
            }
        }
    }

    private func redrawRows() {
        let selected = table.selectedRow
        suppressNextSelectionSlide = true
        table.reloadData()
        if results.indices.contains(selected) {
            table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
        }
        syncSelectionPill(animated: false)
    }

    /// Increase Contrast, Reduce Motion, Reduce Transparency or the accent colour changed while Psst is running.
    @objc func displayOptionsChanged() {
        iconStore.invalidateAppearanceCache()
        LauncherTheme.forgetPalettes()
        applyAppearance()
        if settingsLoaded { settings.redraw() }
        if panel.isVisible { redrawRows() } else { scheduleOffscreenPrepare() }
    }

    func showSettingsPreview() {
        previewingFromSettings = true
        setClipboardMode(false)
        updateResults()
        positionPreviewNextToSettings()
        panel.orderFront(nil)
        panel.displayIfNeeded()
        refreshApplications()
    }

    func positionPreviewNextToSettings() {
        guard settingsLoaded, let area = (settings.windowScreen ?? NSScreen.main)?.visibleFrame else { return }
        let sFrame = settings.windowFrame
        let size = panel.frame.size
        let gap: CGFloat = 18
        let y = max(area.minY + 12, min(sFrame.maxY - size.height, area.maxY - size.height - 12))
        let leftX = sFrame.minX - size.width - gap
        let rightX = sFrame.maxX + gap
        let x: CGFloat
        if leftX >= area.minX + 12 {
            x = leftX
        } else if rightX + size.width <= area.maxX - 12 {
            x = rightX
        } else if area.width >= size.width + gap + sFrame.width + 24 {
            let pairLeft = floor(area.midX - (size.width + gap + sFrame.width) / 2)
            x = pairLeft
            settings.setWindowOrigin(NSPoint(x: pairLeft + size.width + gap, y: sFrame.minY))
        } else {
            x = max(area.minX + 12, min(area.maxX - size.width - 12, rightX))
        }
        panel.lastDragOrigin = nil
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func endSettingsPreview() {
        guard previewingFromSettings else { return }
        previewingFromSettings = false
        panel.orderOut(nil)
    }

    func applyAppearance() {
        needsTableReload = true
        resultsWarmForEmptyAppMode = false
        let layout = appearance.layout
        let theme = appearance.theme
        let palette = theme.palette
        let compact = layout == .compact

        panel.appearance = theme.appearance
        panel.contentView?.layer?.cornerRadius = layout.cornerRadius

        surface.theme = theme
        surface.opacity = appearance.opacity
        surface.cornerRadius = layout.cornerRadius

        headerHeight.constant = layout.searchHeight
        sectionHeight.constant = layout.sectionHeight
        sectionHeader.isHidden = compact
        footerHeight.constant = layout.footerHeight

        searchLeading.constant = compact ? 14 : 18
        searchTrailing.constant = compact ? 12 : 16
        searchIconWidth.constant = compact ? 16 : 20
        searchIcon.symbolConfiguration = .init(pointSize: compact ? 14 : 17, weight: .medium)
        searchIcon.contentTintColor = palette.subtext
        peekWidth.constant = compact ? 19 : 22
        peekHeight.constant = compact ? 19 : 22

        search.font = .systemFont(ofSize: compact ? 16 : 21, weight: .regular)
        search.textColor = palette.text
        updateSearchPlaceholder()
        applyFieldEditorCaretColor()

        clearButton.contentTintColor = palette.muted
        clipboardPill.theme = theme
        clipboardPill.isCompact = compact
        peekBadge.theme = theme
        headerDivider.theme = theme
        footerDivider.theme = theme
        footer.theme = theme
        footer.opacity = appearance.opacity

        scrollLeading.constant = layout.horizontalInset
        scrollTrailing.constant = layout.horizontalInset
        scrollTop.constant = layout.listTopPadding
        scrollBottom.constant = layout.listBottomPadding
        sectionLeading.constant = compact ? 14 : 18
        footerLeading.constant = compact ? 12 : 16
        footerTrailing.constant = compact ? 12 : 16

        emptyMessage.textColor = palette.subtext
        statusMessage.textColor = palette.subtext
        for label in [navigateLabel, closeLabel, expandLabel, firstLaunchPrefix, firstLaunchSuffix] {
            label.textColor = palette.subtext
        }
        for keycap in [navigateKey, closeKey, expandKey, firstLaunchKey] {
            keycap.theme = theme
        }
        openTrigger.theme = theme
        openTrigger.isCompact = compact
        selectionPill.theme = theme
        table.rowHeight = layout.rowHeight

        if clipboardPreviewOpen { updateClipboardPreviewContent() }
        updateSectionHeaderText()
        updateClipboardChromeVisibility()
    }

    func updateSearchPlaceholder() {
        let prompt = showingClipboard ? "Search clipboard history…" : "Search apps…"
        let font = NSFont.systemFont(ofSize: appearance.layout == .compact ? 16 : 21, weight: .regular)
        search.placeholderAttributedString = NSAttributedString(
            string: prompt,
            attributes: [.foregroundColor: appearance.theme.palette.muted, .font: font]
        )
        search.setAccessibilityLabel(prompt)
    }

    func applyFieldEditorCaretColor() {
        if let editor = search.currentEditor() as? NSTextView {
            editor.insertionPointColor = appearance.theme.palette.accent
        }
    }

    func updateClipboardChromeVisibility() {
        let enabled = clipboard.isEnabled
        clipboardPill.isHidden = !enabled
        clipboardPill.isActive = showingClipboard
    }

    func updateSectionHeaderText() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if showingClipboard {
            title = "CLIPBOARD HISTORY"
        } else if !query.isEmpty {
            title = "RESULTS"
        } else if let key = results.first?.historyKey, choices.pins.contains(key) {
            title = history.hasRecentApplications ? "FAVORITES & RECENT" : "FAVORITES & APPS"
        } else if history.hasRecentApplications {
            title = "RECENT"
        } else {
            title = "APPLICATIONS"
        }
        sectionLabel.attributedStringValue = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: appearance.theme.palette.muted,
                .kern: 0.9
            ]
        )
    }

}
