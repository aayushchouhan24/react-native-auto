#!/usr/bin/env node
const { spawn, spawnSync } = require('child_process')
const fs = require('fs')
const os = require('os')
const path = require('path')
const { doctor, nodeProblem } = require('./doctor')

const platform = os.platform()
const scripts = path.join(__dirname, '..', 'scripts')

const usage = `Usage:
  npx react-native-auto           Set up this computer, then choose whether to create an app
  npx react-native-auto MyApp     Set up, then create and start MyApp
  npx react-native-auto doctor    Check the setup without changing anything`

function showSupport() {
    console.log(`
--------------------------------------------------------
  Made by Aayush Chouhan

  If this saved you time, show your support:
    Star the repo   https://github.com/aayushchouhan24/react-native-auto
    Sponsor me      https://github.com/sponsors/aayushchouhan24
    Follow me       https://github.com/aayushchouhan24
    My other work   https://github.com/aayushchouhan24?tab=repositories
    LinkedIn        https://www.linkedin.com/in/aayushchouhan24/
    Instagram       https://www.instagram.com/aayushchouhan_24/
--------------------------------------------------------
`)
}

// Resolves to true when the command succeeds.
function run(command, args, options = {}) {
    return new Promise((resolve) => {
        // Inherit the terminal so prompts work, such as the Homebrew password.
        const child = spawn(command, args, { stdio: 'inherit', ...options })
        child.on('error', (error) => {
            console.error(`Could not start ${command}: ${error.message}`)
            resolve(false)
        })
        child.on('exit', (code) => resolve(code === 0))
    })
}

function nameProblem(name) {
    // The name also reaches a shell in createApp, so keep this strict.
    if (!/^[A-Za-z][A-Za-z0-9]*$/.test(name)) return 'Use only letters and numbers, and start with a letter.'
    if (fs.existsSync(name)) return `A file or folder named ${name} already exists here.`
    return null
}

async function askForApp() {
    if (!process.stdin.isTTY) return null
    // Loaded here because old Node versions lack it, and they must still reach the update message.
    const readline = require('readline/promises')
    const prompt = readline.createInterface({ input: process.stdin, output: process.stdout })
    try {
        const answer = (await prompt.question('Create a React Native app after the setup? (y/N) ')).trim()
        if (!/^y(es)?$/i.test(answer)) return null
        while (true) {
            const name = (await prompt.question('App name: ')).trim()
            const problem = nameProblem(name)
            if (!problem) return name
            console.log(problem)
        }
    } finally {
        prompt.close()
    }
}

// Prints what may go wrong before the long install. Returns a message when the setup cannot run at all.
function preflight(name) {
    if (platform === 'win32') {
        const policy = spawnSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', 'Get-ExecutionPolicy'], { encoding: 'utf8' })
        if (policy.error) return `Could not start PowerShell: ${policy.error.message}`
        if (/Restricted|AllSigned/.test(policy.stdout)) return 'Your organization blocks PowerShell scripts on this computer. Ask your administrator to allow them.'
    }

    const { bavail, bsize } = fs.statfsSync(os.homedir())
    const freeGb = Math.floor(bavail * bsize / 1e9)
    if (freeGb < 15) console.log(`Warning: only ${freeGb} GB of disk space is free. A full setup needs about 15 GB.`)

    const target = name ? path.resolve(name) : ''
    for (const folder of [os.homedir(), target]) {
        if (/[^\x21-\x7E]/.test(folder)) console.log(`Warning: Android builds can fail because this path has spaces or non-English letters: ${folder}`)
    }
    if (platform === 'win32' && target.length > 60) console.log(`Warning: Android builds can fail in long Windows paths. A short folder such as C:\\dev is safer than: ${target}`)
    return null
}

// Returns the environment with the new tools, or null when the setup fails.
async function setUp() {
    const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'react-native-auto-'))
    const envFile = path.join(folder, 'env')
    const options = { env: { ...process.env, RN_AUTO_ENV: envFile } }
    try {
        const ok = platform === 'win32'
            ? await run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(scripts, 'windows.ps1')], options)
            : await run('/bin/bash', [path.join(scripts, 'unix.sh')], options)
        if (!ok) return null
        const [javaHome, sdk] = fs.readFileSync(envFile, 'utf8').split('\n')
        const env = { ...process.env, JAVA_HOME: javaHome, ANDROID_HOME: sdk }
        if (env.ANDROID_SDK_ROOT) env.ANDROID_SDK_ROOT = sdk
        // Windows names it Path, and a second PATH key would hide it.
        const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH'
        env[pathKey] = [
            path.join(javaHome, 'bin'),
            path.join(sdk, 'platform-tools'),
            path.join(sdk, 'emulator'),
            env[pathKey]
        ].join(path.delimiter)
        return env
    } finally {
        fs.rmSync(folder, { recursive: true, force: true })
    }
}

async function createApp(name, env) {
    // npx and npm are .cmd files on Windows, which need a shell.
    console.log(`\nCreating ${name}...`)
    if (!await run(`npx --yes @react-native-community/cli@latest init ${name}`, [], { env, shell: true })) {
        console.error(`Your computer is set up, but creating ${name} failed. Delete the ${name} folder if it exists, then run: npx react-native-auto ${name}`)
        return false
    }
    console.log(`\nStarting ${name} on Android. The first build takes several minutes.`)
    if (!await run('npm run android', [], { env, shell: true, cwd: path.resolve(name) })) {
        console.error(`${name} was created, but it did not start. Open a new terminal and run:\n  cd ${name}\n  npm run android`)
        return false
    }
    return true
}

async function main() {
    const [argument, ...extra] = process.argv.slice(2)

    if (argument === '--help' || argument === '-h') return console.log(usage)
    if (extra.length || (argument && argument.startsWith('-'))) {
        console.error(usage)
        process.exitCode = 1
        return
    }
    if (argument === 'doctor') {
        if (!doctor()) process.exitCode = 1
        return
    }

    const problem = nodeProblem()
        || (!['win32', 'darwin', 'linux'].includes(platform) && `Unsupported platform: ${platform}`)
        || (argument && nameProblem(argument))
    if (problem) {
        console.error(problem)
        process.exitCode = 1
        return
    }

    console.log('This setup accepts the Android SDK licenses for you: https://developer.android.com/studio/terms')
    // Ask first, so the long install can run unattended.
    const name = argument || await askForApp()

    const blocker = preflight(name)
    if (blocker) {
        console.error(blocker)
        process.exitCode = 1
        return
    }

    const env = await setUp()
    if (!env) {
        console.error('Setup failed. Report it: https://github.com/aayushchouhan24/react-native-auto/issues')
        process.exitCode = 1
        return
    }
    if (name && !await createApp(name, env)) process.exitCode = 1
    showSupport()
}

main()
