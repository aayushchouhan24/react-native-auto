const { spawnSync } = require('child_process')
const fs = require('fs')
const os = require('os')
const path = require('path')

const windows = os.platform() === 'win32'
const windowsOnArm = windows && (os.arch() === 'arm64' || /arm/i.test(process.env.PROCESSOR_IDENTIFIER || ''))

// Matches "engines" in react-native 0.89. Must run on very old Node, so it can tell those users to update.
function nodeProblem(version = process.versions.node) {
    const [major, minor] = version.split('.').map(Number)
    if ((major === 22 && minor >= 13) || (major === 24 && minor >= 3) || major >= 26) return null
    return `React Native does not support Node ${version}. Install the LTS version from https://nodejs.org (22.13+, 24.3+ or 26+) and run this again.`
}

function hasEntries(folder, pattern = /./) {
    try {
        return fs.readdirSync(folder).some((name) => pattern.test(name))
    } catch {
        return false
    }
}

// Runs a tool, because a damaged one can still have all its files.
function output(file, args) {
    // avdmanager would look for virtual devices in XDG_CONFIG_HOME, but the emulator does not.
    const options = { encoding: 'utf8', env: { ...process.env, XDG_CONFIG_HOME: undefined } }
    // Node refuses to start .bat files without a shell.
    const batch = file.endsWith('.bat')
    const result = batch
        ? spawnSync(`"${file}" ${args.join(' ')}`, { ...options, shell: true })
        : spawnSync(file, args, options)
    return { ok: result.status === 0, text: `${result.stdout || ''}${result.stderr || ''}` }
}

// Read-only. Returns true when everything passes.
function doctor(env = process.env) {
    const javaHome = env.JAVA_HOME || ''
    const sdk = env.ANDROID_HOME || ''
    const oldSdk = env.ANDROID_SDK_ROOT || ''
    const inSdk = (...parts) => path.join(sdk, ...parts)
    const tool = (name) => inSdk('cmdline-tools', 'latest', 'bin', windows ? `${name}.bat` : name)
    const sdkExists = sdk !== '' && fs.existsSync(sdk)

    const checks = [
        ['Supported Node.js', !nodeProblem(), process.versions.node],
        ['JAVA_HOME points to a working JDK 17', javaHome !== '' && /^javac 17[.\s]/m.test(output(path.join(javaHome, 'bin', 'javac'), ['-version']).text), javaHome || 'JAVA_HOME is not set'],
        ['ANDROID_HOME points to an SDK', sdkExists, sdk || 'ANDROID_HOME is not set']
    ]
    if (oldSdk) checks.push(['ANDROID_SDK_ROOT matches ANDROID_HOME', path.resolve(oldSdk) === path.resolve(sdk), oldSdk])
    if (sdkExists) {
        checks.push(
            ['Android command-line tools', /^\d+\.\d/m.test(output(tool('sdkmanager'), ['--version']).text)],
            ['Android platform', hasEntries(inSdk('platforms'), /^android-/)],
            ['Android build tools', hasEntries(inSdk('build-tools'))],
            ['adb', /Android Debug Bridge/.test(output(inSdk('platform-tools', 'adb'), ['--version']).text)]
        )
        if (!windowsOnArm) {
            const emulator = inSdk('emulator', 'emulator')
            const works = /emulator version/.test(output(emulator, ['-version']).text)
            checks.push(
                ['Emulator', works],
                ['Virtualization for the emulator', works && output(emulator, ['-accel-check']).ok, 'turn it on in your BIOS, or use a phone'],
                ['Virtual device', output(tool('avdmanager'), ['list', 'avd', '-c']).text.split(/\r?\n/).some((line) => /^[\w.-]+$/.test(line))]
            )
        }
    }

    for (const [name, ok, detail] of checks) {
        console.log(`  ${ok ? '[ok]     ' : '[problem]'} ${name}${!ok && detail ? ` (${detail})` : ''}`)
    }

    const healthy = checks.every(([, ok]) => ok)
    console.log(healthy
        ? '\nEverything is ready.'
        : '\nIf you just ran the setup, open a new terminal and check again. Otherwise fix it with: npx react-native-auto')
    if (nodeProblem()) console.log(nodeProblem())
    return healthy
}

module.exports = { doctor, nodeProblem }
