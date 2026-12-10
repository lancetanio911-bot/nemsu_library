
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase_config.dart';

class RegistrationDetailsSection extends StatefulWidget {
  const RegistrationDetailsSection({super.key});

  @override
  State<RegistrationDetailsSection> createState() =>
      RegistrationDetailsSectionState();
}

class RegistrationDetailsSectionState
    extends State<RegistrationDetailsSection> {
  final _contactNumberController = TextEditingController();
  final _picker = ImagePicker();

  XFile? _selectedPhoto;
  Uint8List? _photoBytes;

  bool _uploading = false;

  @override
  void dispose() {
    _contactNumberController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1200,
        maxHeight: 1200,
      );

      if (photo == null) return;

      final bytes = await photo.readAsBytes();

      if (!mounted) return;

      setState(() {
        _selectedPhoto = photo;
        _photoBytes = bytes;
      });
    } catch (error) {
      _showMessage('Unable to select photo: $error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> saveForUser(String userId) async {
    final contactNumber = _contactNumberController.text.trim();

    if (contactNumber.length < 7 || contactNumber.length > 20) {
      throw Exception(
        'Contact number must contain 7 to 20 characters.',
      );
    }

    if (_selectedPhoto == null || _photoBytes == null) {
      throw Exception('Please select a profile photo.');
    }

    setState(() {
      _uploading = true;
    });

    try {
      final extension =
          _selectedPhoto!.name.split('.').last.toLowerCase();

      final allowedExtensions = ['jpg', 'jpeg', 'png', 'webp'];

      if (!allowedExtensions.contains(extension)) {
        throw Exception(
          'Please select a JPG, JPEG, PNG, or WEBP image.',
        );
      }

      final mimeType = extension == 'png'
          ? 'image/png'
          : extension == 'webp'
              ? 'image/webp'
              : 'image/jpeg';

      final fileName =
          'registration_${DateTime.now().millisecondsSinceEpoch}.$extension';

      final filePath = '$userId/$fileName';

      final supabase = SupabaseConfig.client;

      await supabase.storage
          .from('library-id-photos')
          .uploadBinary(
            filePath,
            _photoBytes!,
            fileOptions: FileOptions(
              contentType: mimeType,
              upsert: false,
            ),
          );

      await supabase.rpc(
        'update_my_registration_details',
        params: {
          'p_contact_number': contactNumber,
          'p_profile_photo_url': filePath,
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Contact Information',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Color(0xFF174A73),
          ),
        ),

        const SizedBox(height: 16),

        TextFormField(
          controller: _contactNumberController,
          keyboardType: TextInputType.phone,
          maxLength: 20,
          decoration: const InputDecoration(
            labelText: 'Contact Number',
            hintText: 'Example: 09XXXXXXXXX',
            prefixIcon: Icon(Icons.phone_outlined),
            border: OutlineInputBorder(),
          ),
          validator: (value) {
            final number = value?.trim() ?? '';

            if (number.isEmpty) {
              return 'Enter your contact number.';
            }

            if (number.length < 7 || number.length > 20) {
              return 'Enter a valid contact number.';
            }

            return null;
          },
        ),

        const SizedBox(height: 20),

        const Text(
          'Profile Photo',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Color(0xFF174A73),
          ),
        ),

        const SizedBox(height: 8),

        const Text(
          'Select a clear, recent 1×1 profile picture. JPG, PNG, and WEBP images are supported.',
          style: TextStyle(
            fontSize: 13,
            color: Colors.grey,
            height: 1.4,
          ),
        ),

        const SizedBox(height: 16),

        Center(
          child: Container(
            width: 130,
            height: 130,
            decoration: BoxDecoration(
              border: Border.all(
                color: const Color(0xFF174A73),
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(8),
              color: const Color(0xFFF3F6FA),
            ),
            clipBehavior: Clip.antiAlias,
            child: _photoBytes != null
                ? Image.memory(
                    _photoBytes!,
                    fit: BoxFit.cover,
                    width: 130,
                    height: 130,
                  )
                : const Icon(
                    Icons.person,
                    size: 75,
                    color: Colors.grey,
                  ),
          ),
        ),

        const SizedBox(height: 12),

        OutlinedButton.icon(
          onPressed: _uploading ? null : _pickPhoto,
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(
            _selectedPhoto == null
                ? 'SELECT PROFILE PHOTO'
                : 'CHANGE PROFILE PHOTO',
          ),
        ),

        if (_selectedPhoto != null) ...[
          const SizedBox(height: 6),
          Text(
            _selectedPhoto!.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
        ],

        if (_uploading) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 6),
          const Text(
            'Uploading profile photo...',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
        ],
      ],
    );
  }
}
