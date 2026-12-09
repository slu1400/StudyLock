#!/usr/bin/env ruby
# يولّد StudyLock.xcodeproj. ما تحتاج تشغله: المشروع جاهز. لو أضفت ملفات Swift جديدة:
#   gem install xcodeproj && ruby Tools/generate_xcodeproj.rb
require 'xcodeproj'
ROOT = File.expand_path('..', __dir__)
path = File.join(ROOT, 'StudyLock.xcodeproj')
FileUtils.rm_rf(path)
project = Xcodeproj::Project.new(path)
project.root_object.attributes['LastUpgradeCheck'] = '1600'
project.root_object.development_region = 'ar'
project.root_object.known_regions = ['ar', 'en', 'Base']

def add_dir(project, group, dir, target_list, exts = ['.swift'])
  Dir.children(File.join(ROOT, dir)).sort.each do |name|
    rel = File.join(dir, name)
    full = File.join(ROOT, rel)
    if File.directory?(full)
      sub = group.new_group(name, name)
      add_dir(project, sub, rel, target_list, exts)
    elsif exts.include?(File.extname(name))
      ref = group.new_file(name)
      target_list.each { |t| t.add_file_references([ref]) }
    end
  end
end

app = project.new_target(:application, 'StudyLock', :osx, '14.0')
guard_t = project.new_target(:command_line_tool, 'StudyLockGuard', :osx, '14.0')

shared = project.main_group.new_group('Shared', 'Shared')
add_dir(project, shared, 'Shared', [app, guard_t])

app_group = project.main_group.new_group('StudyLock', 'StudyLock')
%w[App Core DesignSystem Screens].each do |d|
  g = app_group.new_group(d, d)
  add_dir(project, g, File.join('StudyLock', d), [app])
end
app_group.new_file('Info.plist')
res = app_group.new_group('Resources', 'Resources')
%w[Content Fonts Art Installer].each do |d|
  next unless File.directory?(File.join(ROOT, 'StudyLock/Resources', d))
  ref = res.new_reference(d)
  ref.last_known_file_type = 'folder'
  app.resources_build_phase.add_file_reference(ref)
end

guard_group = project.main_group.new_group('StudyLockGuard', 'StudyLockGuard')
add_dir(project, guard_group, 'StudyLockGuard', [guard_t])

tools = project.main_group.new_group('Tools', 'Tools')
tools.new_file('ContentBuilder.py')
%w[install.command uninstall.command build-release.command README.md].each do |f|
  project.main_group.new_file(f) if File.exist?(File.join(ROOT, f))
end

common = {
  'SWIFT_VERSION' => '5.0',
  'MACOSX_DEPLOYMENT_TARGET' => '14.0',
  'CODE_SIGN_IDENTITY' => '-',
  'CODE_SIGN_STYLE' => 'Manual',
  # رقم البناء: build-release.command يمرره من CI (رقم التشغيل)، والتحديث التلقائي يقارن فيه.
  'CURRENT_PROJECT_VERSION' => '0',
  'MARKETING_VERSION' => '1.0',
  'DEVELOPMENT_TEAM' => '',
  'ENABLE_HARDENED_RUNTIME' => 'NO',
  'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO',
  'SWIFT_STRICT_CONCURRENCY' => 'minimal',
}
app.build_configurations.each do |c|
  s = c.build_settings
  s.merge!(common)
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.moj.studylock'
  s['PRODUCT_NAME'] = 'StudyLock'
  s['INFOPLIST_FILE'] = 'StudyLock/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['ENABLE_APP_SANDBOX'] = 'NO'
  s['COMBINE_HIDPI_IMAGES'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/../Frameworks']
  # نسخة التطوير فيها المخرج السري والساعة المزيفة. نسخة الإصدار تنبني بدونها أصلاً.
  s['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = c.name == 'Debug' ? 'DEBUG DEV_ESCAPE' : ''
end
guard_t.build_configurations.each do |c|
  s = c.build_settings
  s.merge!(common)
  s['PRODUCT_NAME'] = 'StudyLockGuard'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.moj.studylock.guard'
  s['SKIP_INSTALL'] = 'YES'
  s['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = c.name == 'Debug' ? 'DEBUG' : ''
end

# الحارس يدخل حزمة التطبيق: Contents/MacOS/StudyLockGuard
app.add_dependency(guard_t)
copy = app.new_copy_files_build_phase('Embed Guard')
copy.symbol_dst_subfolder_spec = :executables
bf = copy.add_file_reference(guard_t.product_reference)
bf.settings = { 'ATTRIBUTES' => ['CodeSignOnCopy'] }

# نسخة التطوير: ملف الإجابات ينسخ لمجلد التطوير (مو داخل التطبيق).
phase = app.new_shell_script_build_phase('Copy dev answers (Debug only)')
phase.shell_script = <<~SH
  if [ "$CONFIGURATION" = "Debug" ] && [ -f "$SRCROOT/Build/StudyLock-Answers.pack" ]; then
    mkdir -p "$HOME/Library/Application Support/StudyLock-Dev"
    cp "$SRCROOT/Build/StudyLock-Answers.pack" "$HOME/Library/Application Support/StudyLock-Dev/StudyLock-Answers.pack"
  fi
SH
phase.always_out_of_date = '1'

project.save

scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, nil, launch_target: true)
scheme.launch_action.build_configuration = 'Debug'
scheme.archive_action.build_configuration = 'Release'
scheme.save_as(path, 'StudyLock', true)

rel = Xcodeproj::XCScheme.new
rel.configure_with_targets(app, nil, launch_target: true)
rel.launch_action.build_configuration = 'Release'
rel.archive_action.build_configuration = 'Release'
rel.save_as(path, 'StudyLock (Release, locked)', true)

g = Xcodeproj::XCScheme.new
g.configure_with_targets(guard_t, nil)
g.save_as(path, 'StudyLockGuard', true)
puts "OK: #{path}"
