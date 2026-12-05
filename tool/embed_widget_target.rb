#!/usr/bin/env ruby
# frozen_string_literal: true

# Embeds the iPhone and iPad widget extension in the Flutter Runner project (#83 PR 3, ADR-0024).
#
# Same pattern as embed_watch_target.rb: the script creates the BeyondRepWidgets app extension
# target when it is missing and always syncs it with the disk. The extension compiles the Swift
# files in apps/mobile/ios/BeyondRepWidgets and the BeyondRepWidgetCore package sources by
# reference (no Swift Package Manager dependency). Runner gets a target dependency and an
# "Embed Foundation Extensions" phase that copies the .appex into Runner.app/PlugIns. A second
# run changes nothing; other targets and Runner's own files are never touched.
#
#   cd tool && bundle install && bundle exec ruby embed_widget_target.rb [path/to/Runner.xcodeproj]
#
# No signing identity, team or profile is written: signing stays automatic and is supplied by
# the build (Codemagic integration), never by the repository.

require "xcodeproj"

TARGET = "BeyondRepWidgets"
BUNDLE_ID = "in.beyondrep.app.widgets"
DEPLOYMENT_TARGET = "17.0"
EMBED_PHASE = "Embed Foundation Extensions"
# Relative to the directory holding Runner.xcodeproj (apps/mobile/ios).
SOURCE_DIRS = [
  "BeyondRepWidgets",
  "Packages/BeyondRepWidgetCore/Sources/BeyondRepWidgetCore",
].freeze
XCCONFIG = "Flutter/Widgets.xcconfig"

default = File.expand_path("../apps/mobile/ios/Runner.xcodeproj", __dir__)
project_path = File.expand_path(ARGV[0] || default)
project = Xcodeproj::Project.open(project_path)
ios_dir = File.dirname(project_path)
# BEYONDREP_WIDGETS_IOS_DIR lets the tests sync a scratch copy of the project against the sources.
source_root = File.expand_path(ENV["BEYONDREP_WIDGETS_IOS_DIR"] || ios_dir)

runner = project.targets.find { |t| t.name == "Runner" } or abort("Runner target not found")

widgets = project.targets.find { |t| t.name == TARGET }
if widgets.nil?
  widgets = project.new_target(:app_extension, TARGET, :ios, DEPLOYMENT_TARGET, nil, :swift)

  # new_target links Foundation through an SDK-versioned path; the SDK links it on its own, and
  # a pinned SDK path would break on another Xcode.
  frameworks = widgets.frameworks_build_phase
  frameworks.files.dup.each do |build_file|
    ref = build_file.file_ref
    frameworks.remove_build_file(build_file)
    ref&.remove_from_project
  end
  project.frameworks_group["iOS"]&.remove_from_project

  # Version numbers follow the app through Flutter's generated xcconfig, without the CocoaPods
  # settings that Debug/Release.xcconfig add (the extension links no pods).
  xcconfig = File.join(ios_dir, XCCONFIG)
  File.write(xcconfig, "#include \"Generated.xcconfig\"\n") unless File.exist?(xcconfig)
  flutter_group = project.main_group["Flutter"] or abort("Flutter group not found")
  xcconfig_ref = flutter_group.files.find { |f| f.path == XCCONFIG } || flutter_group.new_reference(XCCONFIG)
  xcconfig_ref.name = "Widgets.xcconfig"
  widgets.build_configurations.each { |config| config.base_configuration_reference = xcconfig_ref }
end

widgets.build_configurations.each do |config|
  # CFBundleDisplayName comes from BeyondRepWidgets/Info.plist.
  config.build_settings.delete("INFOPLIST_KEY_CFBundleDisplayName")
  config.build_settings.merge!(
    "PRODUCT_BUNDLE_IDENTIFIER" => BUNDLE_ID,
    "PRODUCT_NAME" => "$(TARGET_NAME)",
    "IPHONEOS_DEPLOYMENT_TARGET" => DEPLOYMENT_TARGET,
    "TARGETED_DEVICE_FAMILY" => "1,2",
    "SWIFT_VERSION" => "5.0",
    "APPLICATION_EXTENSION_API_ONLY" => "YES",
    "SKIP_INSTALL" => "YES",
    "CODE_SIGN_STYLE" => "Automatic",
    "CODE_SIGN_ENTITLEMENTS" => "BeyondRepWidgets/BeyondRepWidgets.entitlements",
    # The plist holds NSExtension and the version keys; Xcode generates the rest.
    "INFOPLIST_FILE" => "BeyondRepWidgets/Info.plist",
    "GENERATE_INFOPLIST_FILE" => "YES",
    "MARKETING_VERSION" => "$(FLUTTER_BUILD_NAME)",
    "CURRENT_PROJECT_VERSION" => "$(FLUTTER_BUILD_NUMBER)",
    "LD_RUNPATH_SEARCH_PATHS" => "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks",
  )
end

# Runner builds and embeds the extension.
unless runner.dependencies.any? { |d| d.target == widgets }
  runner.add_dependency(widgets)
end
phase = runner.copy_files_build_phases.find { |bp| bp.name == EMBED_PHASE }
if phase.nil?
  phase = runner.new_copy_files_build_phase(EMBED_PHASE)
  phase.dst_subfolder_spec = "13" # PlugIns
  phase.dst_path = ""
end
unless phase.files_references.include?(widgets.product_reference)
  build_file = phase.add_file_reference(widgets.product_reference, true)
  build_file.settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }
end
# Flutter's "Thin Binary" script rewrites the app bundle, so a copy phase placed after it forms a
# dependency cycle. Keep the extension embed after the other embed phases, before "Thin Binary".
thin_index = runner.build_phases.index { |bp| bp.display_name == "Thin Binary" }
abort("Thin Binary phase not found") unless thin_index
if runner.build_phases.index(phase) != thin_index - 1
  runner.build_phases.delete(phase)
  thin_index = runner.build_phases.index { |bp| bp.display_name == "Thin Binary" }
  runner.build_phases.insert(thin_index, phase)
end

# Sync the group with the Swift files on disk, as paths relative to apps/mobile/ios.
group = project.main_group[TARGET] || project.main_group.new_group(TARGET)
wanted = SOURCE_DIRS.flat_map do |dir|
  files = Dir.glob(File.join(source_root, dir, "*.swift")).sort
  abort("no Swift sources under #{dir}") if files.empty?
  files
end.map { |f| f.delete_prefix("#{source_root}/") }

existing = group.files.to_h { |ref| [ref.path, ref] }
(existing.keys - wanted).each do |path|
  ref = existing[path]
  widgets.source_build_phase.remove_file_reference(ref)
  ref.remove_from_project
end
(wanted - existing.keys).each do |path|
  ref = group.new_reference(path)
  widgets.add_file_references([ref])
end

project.save
puts "Embedded #{TARGET} in #{project_path}."
