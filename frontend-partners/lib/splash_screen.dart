import 'package:flutter/material.dart';
import 'package:animated_splash_screen/animated_splash_screen.dart';
import 'package:lottie/lottie.dart';
import 'package:page_transition/page_transition.dart';
import 'utils/startup_logger.dart';

class AnimatedSplashScreenPage extends StatelessWidget {
  final Widget nextScreen;
  
  const AnimatedSplashScreenPage({super.key, required this.nextScreen});

  @override
  Widget build(BuildContext context) {
    StartupLogger.logBuild('AnimatedSplashScreenPage');
    StartupLogger.log('Loading Lottie animation: Car animation.json');
    
    return AnimatedSplashScreen(
      splash: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: _buildLottieWithErrorHandling(),
          ),
          const SizedBox(height: 20),
          Expanded(
            flex: 1,
            child: Column(
              children: const [
                Text(
                  'XICAR DRIVER',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Your Trusted Ride Partner',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: Colors.black54,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      nextScreen: nextScreen,
      splashIconSize: 400,
      duration: 3000,
      splashTransition: SplashTransition.fadeTransition,
      pageTransitionType: PageTransitionType.fade,
      backgroundColor: Colors.white,
      animationDuration: const Duration(milliseconds: 1000),
    );
  }

  Widget _buildLottieWithErrorHandling() {
    return Lottie.asset(
      'Car animation.json',
      fit: BoxFit.contain,
      onLoaded: (composition) {
        StartupLogger.logSuccess('Lottie animation loaded successfully');
      },
      errorBuilder: (context, error, stackTrace) {
        StartupLogger.logError('Lottie animation failed to load', error, stackTrace);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error, color: Colors.red, size: 48),
              const SizedBox(height: 16),
              const Text('Failed to load animation'),
              const SizedBox(height: 8),
              Text(error.toString(), style: const TextStyle(fontSize: 12)),
            ],
          ),
        );
      },
    );
  }
}
