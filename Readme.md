<p align="center">
  <img src="https://raw.githubusercontent.com/aayushchouhan24/react-native-auto/main/docs/banner.png" alt="react-native-auto: set up a complete React Native environment in one command" width="100%">
</p>

# React Native Auto - React Native Environment Setup Script


**react-native-auto** is an easy-to-use command-line tool that automates the setup of a React Native development environment on Windows, macOS and Linux. It runs the appropriate React Native setup script based on your operating system, ensuring you have everything ready for mobile app development.

## ✨ Features

- Automatically detects your platform: **Windows**, **macOS** or **Linux**.
- Checks an existing setup with `doctor`, without changing anything.
- Creates and starts your first app if you want one.
- Simple one-command setup for the React Native environment.


## 📦 How to run

```bash
npx react-native-auto           # set up this computer, then choose whether to create an app
npx react-native-auto MyApp     # set up, then create and start MyApp
npx react-native-auto doctor    # check the setup without changing anything
```

The script will automatically detect your operating system and run the corresponding React Native setup script.

- On **macOS**, the script will run the setup commands required for React Native development.
- On **Windows**, everything installs into your user account, so no administrator rights are needed.
- On **Linux** (x86_64), everything installs into your home folder without `sudo`. You need `curl`, `unzip` and `tar`. The emulator also needs KVM.

You need a Node.js version that React Native supports: 22.13+, 24.3+ or 26+. The LTS version from [nodejs.org](https://nodejs.org) works. The setup accepts the [Android SDK licenses](https://developer.android.com/studio/terms) for you.


## 🛠️ Creating a React Native Project

`npx react-native-auto MyApp` does this for you. To do it by hand after the setup, open a new terminal and run:

```bash
npx @react-native-community/cli@latest init ProjectName
```

This will initialize a new React Native project in a folder named `ProjectName`. After the project is created, navigate to the project directory:

```bash
cd ProjectName
```

Now, run the Android application with:

```bash
npm run android
```

This command will start the Android emulator (if configured) or run the app on a connected Android device.


## 📑 How It Works

The setup scripts ship inside the package, in [`scripts/`](scripts). Working tools you already have are kept, and damaged ones are repaired.

1. **macOS**: Installs Homebrew, Watchman, JDK 17, the Android SDK and an emulator, then adds the variables to your shell profile.
2. **Windows**: Installs JDK 17, the Android SDK and an emulator, then sets `JAVA_HOME`, `ANDROID_HOME` and `Path` for your user.
3. **Linux**: Installs JDK 17, the Android SDK and an emulator, then adds the variables to `~/.bashrc`, `~/.zshrc` or `~/.profile`.

If `JAVA_HOME` points to another Java version, it is changed to JDK 17 and the old value is printed.

## 🖥️ Supported Platforms

- **macOS**: Supports React Native development on macOS systems.
- **Windows**: Supports React Native development on Windows systems.
- **Linux**: Supports React Native development on x86_64 Linux systems.


## 🌟 Meet the Creator

In the ever-evolving world of mobile app development, **Aayush Chouhan** has crafted a seamless tool to get you started with React Native quickly and easily.

### 🎮 Aayush Chouhan - [@aayushchouhan24](https://github.com/aayushchouhan24)

![Aayush Chouhan](https://gravatar.com/userimage/226260988/f5429ad9b09c533449dab984eb05cdbf.jpeg?size=1024)

Aayush Chouhan is a passionate developer, specializing in mobile and web development. With a strong background in programming, he continuously strives to simplify the developer experience, ensuring that developers can focus more on building and less on setting up their environment.

[![Instagram](https://img.shields.io/badge/Instagram-%23E4405F.svg?style=for-the-badge&logo=Instagram&logoColor=white)](https://www.instagram.com/aayushchouhan_24/) [![LinkedIn](https://img.shields.io/badge/linkedin-%230077B5.svg?style=for-the-badge&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/aayushchouhan24/) [![GitHub](https://img.shields.io/badge/github-%23121011.svg?style=for-the-badge&logo=github&logoColor=white)](https://github.com/aayushchouhan24)

## 💖 Support

If this tool saved you time, [sponsor me on GitHub](https://github.com/sponsors/aayushchouhan24) or star the [repository](https://github.com/aayushchouhan24/react-native-auto).

## 🤝 Contributing

We welcome contributions to enhance this tool! If you have ideas for new features or improvements, please feel free to open an issue or submit a pull request on our [GitHub repository](https://github.com/aayushchouhan24/react-native-auto).

## 📄 License

`react-native-auto` is licensed under the ISC License. For more information, refer to the [LICENSE](LICENSE) file.

## 🙌 Acknowledgements

- **[React Native](https://reactnative.dev/):** The framework for building native mobile apps using React.
- **[macOS](https://www.apple.com/macos/):** The operating system for Apple devices.
- **[Windows](https://www.microsoft.com/windows/):** The operating system for Microsoft devices.
