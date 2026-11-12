import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:futsal_dai/src/helper/cache_manager.dart';
import 'package:futsal_dai/src/helper/log_helper.dart';
import 'package:futsal_dai/src/model/group_model.dart';
import 'package:futsal_dai/src/widgets/custom_toast.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GroupController extends GetxController {
  final SupabaseClient supabase = Supabase.instance.client;

  // Custom text controllers matching your existing code structure
  final formKey = GlobalKey<FormState>();
  final TextEditingController groupNameCon     = TextEditingController();
  final TextEditingController descriptionCon   = TextEditingController();
  final TextEditingController searchController = TextEditingController();

  // Observables
  RxList<GroupModel> groupsList = <GroupModel>[].obs;
  var searchResults   = <Map<String, dynamic>>[].obs;
  var selectedMembers = <Map<String, dynamic>>[].obs;
  var isSearching     = false.obs;
  var isLoading       = false.obs;

  // attendance
  var attendanceDetail = <Map<String, dynamic>>[].obs;
  var matchAttendanceMap = <String, dynamic>{}.obs;

  //recruitment
  String selectedFilter = 'All';
  List recruitmentPost = [];
  RxString searchQuery = ''.obs;

  // Search users function
  Future<void> searchUsers(String query) async {
    if (query.trim().isEmpty) {
      searchResults.clear();
      isSearching.value = false;
      return;
    }

    isSearching.value = true;

    try {
      final response = await supabase
          .from('users')
          .select('id, full_name, username, profile_pic')
          .eq('role', 'player')
          .or('full_name.ilike.%$query%,username.ilike.%$query%')
          .limit(8);

      searchResults.assignAll(List<Map<String, dynamic>>.from(response));
      logSuccess();
    } catch (e) {
      logError();
      debugPrint('Error searching users: $e');
    } finally {
      isSearching.value = false;
    }
  }

  // Add user to selected list
  void selectUser(Map<String, dynamic> user) {
    if (!selectedMembers.any((member) => member['id'] == user['id'])) {
      selectedMembers.add(user);
      searchController.clear();
      searchResults.clear();
    }
  }

  // Remove user from selected list
  void removeUser(String userId) {
    selectedMembers.removeWhere((member) => member['id'] == userId);
  }

  // Create Group and Save Members to Supabase
  Future<void> createGroup() async {
    if (!formKey.currentState!.validate()) return;
    if (isLoading.value) return;

    final groupName = groupNameCon.text.trim();
    final description = descriptionCon.text.trim();
    final currentUserId = read('userId');

    isLoading.value = true;

    try {
      // 0. Prevent duplicate group names (case-insensitive)
      await fetchMyGroups();
      // isLoadning.value = true; // re-assert loading (fetchMyGroups resets it)
      final nameExists = groupsList.any(
        (g) => g.name.toLowerCase() == groupName.toLowerCase(),
      );
      if (nameExists) {
        showToast(message: 'A group with this name already exists', isSuccess: false);
        return;
      }

      // 1. Insert into `groups` table
      final groupData = await supabase
          .from('groups')
          .insert({
            'name': groupName,
            'description': description.isNotEmpty ? description : null,
            'created_by': currentUserId,
          })
          .select()
          .single();

      final String newGroupId = groupData['id'];

      // 2. Prepare members payload (Creator + Selected members)
      List<Map<String, dynamic>> membersToInsert = [
        {
          'group_id': newGroupId,
          'user_id': currentUserId,
          'status': 'active',
          'role': 'admin',
        }
      ];

      for (var member in selectedMembers) {
        if (member['id'] != currentUserId) {
          membersToInsert.add({
            'group_id': newGroupId,
            'user_id': member['id'],
            'status': 'pending',
            'role': 'member',
          });
        }
      }

      // 3. Bulk insert into `group_members` table
      await supabase.from('group_members').insert(membersToInsert);
      Get.back(); // Go back to previous screen
      showToast(message: 'Group created successfully!', isSuccess: true);
      logSuccess();
    } catch (e) {
      logError();
      debugPrint('Error creating group: $e');
      showToast(message: 'Failed to create group: $e', isSuccess: false);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchMyGroups() async {
    try {
      isLoading.value = true;
      final currentUserId = supabase.auth.currentUser?.id;
      if (currentUserId == null) return;

      // 1. First, find all group IDs where the current user is an accepted member
      final myMemberships = await supabase
          .from('group_members')
          .select('group_id')
          .eq('user_id', currentUserId)
          .filter('status', 'in', '("active","pending")');

      // Extract the group IDs into a list of strings
      final List<String> groupIds = (myMemberships as List)
          .map((item) => item['group_id'].toString())
          .toList();

      // If the user isn't in any groups, clear the list and exit
      if (groupIds.isEmpty) {
        groupsList.clear();
        return;
      }

      // 2. Fetch those specific groups and include ALL their members (pending & accepted)
      final response = await supabase
          .from('groups')
          .select('''
            id,
            name,
            description,
            image,
            created_by,
            group_members (
              user_id,
              status,
              role,
              users (
                id,
                full_name,
                username,
                profile_pic,
                role
              )
            )
          ''')
          .inFilter('id', groupIds) // Filters only groups you belong to
          .order('created_at', ascending: false);  // Sorting newest first

      groupsList.assignAll(
        (response as List).map((groupJson) => GroupModel.fromJson(groupJson)).toList(),
      );
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to load groups: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addMemberToGroup(String groupId, String userId) async {
    try {
      // Insert into group_members table with 'pending' status
      await supabase.from('group_members').insert({
        'group_id': groupId,
        'user_id': userId,
        'status': 'pending',
        'role': 'member',
      });

      showToast(message: 'Invitation sent successfully!', isSuccess: true);
      logSuccess();
    } catch (e) {
      logError();
      showToast(message: 'Failed to add member: $e', isSuccess: false);
    }
  }

  Future<void> updateGroupInvite(String groupId, String userId, String status) async {
    try {

      if (status == 'active') {
        await supabase
            .from('group_members')
            .update({'status': status})
            .eq('group_id', groupId)
            .eq('user_id', userId);
        showToast(message: 'Invitation updated successfully!', isSuccess: true);
      } else if (status == 'remove') {
        await supabase
            .from('group_members')
            .delete()
            .eq('group_id', groupId)
            .eq('user_id', userId);
        showToast(message: 'Group left successfully!', isSuccess: true);
      }
      logSuccess();

    } catch (e) {
      logError();
      showToast(message: 'Failed to updated member: $e', isSuccess: false);
    }
  }

  Future<void> getGroupData(String groupId) async {
    isLoading.value = true;
    try {
      final response = await supabase
        .from('groups')
        .select('''
          id,
          name,
          description,
          image,
          created_by,
          group_members (
            user_id,
            status,
            role,
            users (
              id,
              full_name,
              username,
              profile_pic,
              role
            )
          )
        ''')
        .eq('id', groupId);

      // Convert the response to a list of mutable maps
      List<Map<String, dynamic>> groupsList = List<Map<String, dynamic>>.from(response);

      // Sort the nested group_members alphabetically by the user's full_name
      for (var group in groupsList) {
        if (group['group_members'] != null) {
          (group['group_members'] as List).sort((a, b) {
            final nameA = a['users']?['full_name'] ?? '';
            final nameB = b['users']?['full_name'] ?? '';
            return nameA.toString().compareTo(nameB.toString());
          });
        }
      }

      // Assign to your observable list
      attendanceDetail.assignAll(groupsList);
      logSuccess();
    } catch (e) {
      logError();
      log('Error fetching favorite venues list: $e');
      showToast(message: 'Could not load favorites.', isSuccess: false);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> getMatchAttendanceData(String groupId, String bookingId) async {
    isLoading.value = true;
    try {
      // 1. Fetch group data and members
      final groupResponse = await supabase
          .from('groups')
          .select('''
            id,
            name,
            description,
            image,
            created_by,
            group_members (
              user_id,
              status,
              role,
              users (
                id,
                full_name,
                username,
                profile_pic,
                role
              )
            )
          ''')
          .eq('id', groupId)
          .eq('group_members.status', 'active');

      List<Map<String, dynamic>> groupsList = List<Map<String, dynamic>>.from(groupResponse);

      // Sort nested members alphabetically
      for (var group in groupsList) {
        if (group['group_members'] != null) {
          (group['group_members'] as List).sort((a, b) {
            final nameA = a['users']?['full_name'] ?? '';
            final nameB = b['users']?['full_name'] ?? '';
            return nameA.toString().compareTo(nameB.toString());
          });
        }
      }
      attendanceDetail.assignAll(groupsList);

      // 2. Fetch match attendance JSON map for this booking
      final attendanceResponse = await supabase
          .from('match_attendance')
          .select('attendance_data')
          .eq('booking_id', bookingId)
          .maybeSingle();

      if (attendanceResponse != null && attendanceResponse['attendance_data'] != null) {
        matchAttendanceMap.assignAll(Map<String, dynamic>.from(attendanceResponse['attendance_data']));
      } else {
        matchAttendanceMap.clear();
      }
      logSuccess();

    } catch (e) {
      logError();
      log('Error fetching match attendance data: $e');
    } finally {
      isLoading.value = false;
    }
  }

  // Function to update user's choice ('IN' or 'OUT')
  Future<void> updateAttendance(String bookingId, String status) async {
    try {
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) return;

      // Update local state map immediately for responsive UI
      matchAttendanceMap[userId] = status;
      matchAttendanceMap.refresh();

      // Send update to Supabase JSON column using jsonb_set
      await supabase.rpc('update_user_attendance', params: {
        'p_booking_id': bookingId,
        'p_user_id': userId,
        'p_status': status,
      });

      if(status == 'IN') {
        await supabase.rpc('add_participant_to_booking', params: {
          'p_booking_id': bookingId,
          'p_user_id': read('userId')
        });
      } else if(status == 'OUT') {
        await supabase.rpc('remove_participant_from_booking', params: {
          'p_booking_id': bookingId,
          'p_user_id': read('userId')
        });
      }
      logSuccess();
      
    } catch (e) {
      logError();
      log('Error updating attendance: $e');
      Get.snackbar('Error', 'Failed to update attendance status', backgroundColor: Colors.red, colorText: Colors.white);
    }
  }

  // recruitment
  // Inside GroupController
  Future<void> postToMercenaryBoard({
    required String bookingId,
    required String groupId,
    required int slotsNeeded,
    required String address,
    required String notes
  }) async {
    try {
      final userId = read('userId'); 
      await supabase
        .from('match_recruitment_posts')
        .insert({
          'match_id'    : bookingId,
          'group_id'    : groupId,
          'creator_id'  : userId,
          'slots_needed': slotsNeeded,
          'address'     : address,
          'status'      : 'open',
        });
      
      Get.back();   // pop dialog

      Get.snackbar(
        'Success',
        'Successfully posted to Mercenary Board!',
        colorText: Colors.white,
        backgroundColor: Colors.green.shade800,
      );
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar(
        'Error',
        'Failed to post: $e',
        colorText: Colors.white,
        backgroundColor: Colors.red.shade800,
      );
    }
  }

  Future<void> fetchRecruitmentPosts() async {
    try {
      final String todayDate = DateTime.now().toIso8601String().split('T')[0];
      final response = await supabase
          .from('v_mercenary_posts')
          .select()
          .eq('status', 'open')
          .gte('booking_date', todayDate)
          .order('booking_date', ascending: true)
          .order('start_time', ascending: true);

      List<Map<String, dynamic>> posts = List<Map<String, dynamic>>.from(response);
      
      sortPosts(posts);
      recruitmentPost = posts;
      update();
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to load mercenary board: $e');
    }
  }

  List<dynamic> get filteredRecruitmentPosts {
    List<dynamic> posts = recruitmentPost;
    final playerId = read('userId') ?? Supabase.instance.client.auth.currentUser?.id;

    // 1. Search Query Filter
    if (searchController.text.isNotEmpty) {
      String query = searchController.text.toLowerCase();
      posts = posts.where((post) {
        String venue = (post['venue_name'] ?? '').toLowerCase();
        String group = (post['group_name'] ?? '').toLowerCase();
        String host = (post['host_name'] ?? '').toLowerCase();
        return venue.contains(query) || group.contains(query) || host.contains(query);
      }).toList();
    }

    // 2. Category / Status Filter
    if (selectedFilter == 'Tonight') {
      String todayStr = DateTime.now().toIso8601String().split('T')[0];
      posts = posts.where((post) {
        bool isToday = post['booking_date'] == todayStr;
        if (!isToday) return false;
        
        // Exclude if user has active/accepted requests
        if (playerId != null) {
          List requesters = post['requester_ids'] ?? [];
          List accepted = post['accepted_ids'] ?? [];
          if (requesters.contains(playerId) || accepted.contains(playerId)) return false;
        }
        return true;
      }).toList();
    } else if (selectedFilter == 'Tomorrow') {
      String tomorrowStr = DateTime.now().add(const Duration(days: 1)).toIso8601String().split('T')[0];
      posts = posts.where((post) {
        bool isTomorrow = post['booking_date'] == tomorrowStr;
        if (!isTomorrow) return false;

        // Exclude if user has active/accepted requests
        if (playerId != null) {
          List requesters = post['requester_ids'] ?? [];
          List accepted = post['accepted_ids'] ?? [];
          if (requesters.contains(playerId) || accepted.contains(playerId)) return false;
        }
        return true;
      }).toList();
    } else if (selectedFilter == 'Later') {
      String tomorrowStr = DateTime.now().add(const Duration(days: 1)).toIso8601String().split('T')[0];
      posts = posts.where((post) {
        bool isLater = post['booking_date'] != null && post['booking_date'].compareTo(tomorrowStr) > 0;
        if (!isLater) return false;

        // Exclude if user has active/accepted requests
        if (playerId != null) {
          List requesters = post['requester_ids'] ?? [];
          List accepted = post['accepted_ids'] ?? [];
          if (requesters.contains(playerId) || accepted.contains(playerId)) return false;
        }
        return true;
      }).toList();
    } else if (selectedFilter == 'My Requests') {
      if (playerId != null) {
        posts = posts.where((post) {
          List requesters = post['requester_ids'] ?? [];
          List accepted = post['accepted_ids'] ?? [];
          bool isMyPost = post['creator_id'] == playerId;
          return isMyPost || requesters.contains(playerId) || accepted.contains(playerId);
        }).toList();
      } else {
        posts = [];
      }
    }

    return posts;
  }

  Future<void> toggleJoinRequest(String postId, bool hasRequested) async {
    try {
      final playerId = read('userId') ?? Supabase.instance.client.auth.currentUser?.id;

      if (playerId == null) {
        Get.snackbar('Error', 'You must be logged in to manage requests.');
        return;
      }

      final postIndex = recruitmentPost.indexWhere((p) => p['post_id'] == postId || p['id'] == postId);

      if (hasRequested) {
        // Cancel the request (delete it)
        await Supabase.instance.client
            .from('match_requests')
            .delete()
            .match({
              'post_id': postId,
              'player_id': playerId,
            });

        if (postIndex != -1) {
          List<dynamic> requesters = List.from(recruitmentPost[postIndex]['requester_ids'] ?? []);
          requesters.remove(playerId);
          recruitmentPost[postIndex]['requester_ids'] = requesters;
        }

        Get.snackbar(
          'Success',
          'Request cancelled successfully',
          colorText: Colors.white,
          backgroundColor: Colors.orange.shade800,
        );
      } else {
        // Use UPSERT instead of INSERT to safely handle previously rejected requests
        await Supabase.instance.client.from('match_requests').upsert({
          'post_id': postId,
          'player_id': playerId,
          'status': 'pending',
        }, onConflict: 'post_id,player_id');

        if (postIndex != -1) {
          List<dynamic> requesters = List.from(recruitmentPost[postIndex]['requester_ids'] ?? []);
          if (!requesters.contains(playerId)) {
            requesters.add(playerId);
          }
          recruitmentPost[postIndex]['requester_ids'] = requesters;
        }

        Get.snackbar(
          'Success',
          'Request sent to the host!',
          colorText: Colors.white,
          backgroundColor: Colors.green.shade800,
        );
      }

      sortPosts(recruitmentPost);
      update(); 
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to update request: $e');
    }
  }

  Future<List<Map<String, dynamic>>> fetchMatchJoinRequests(String postId) async {
    try {
      // 1. Fetch match requests
      final requestsResponse = await supabase
          .from('match_requests')
          .select('id, status, created_at, player_id')
          .eq('post_id', postId);

      List<Map<String, dynamic>> requests = List<Map<String, dynamic>>.from(requestsResponse);

      if (requests.isEmpty) return [];

      // 2. Extract unique player IDs
      final playerIds = requests.map((r) => r['player_id']).toSet().toList();

      // 3. Fetch user profiles for these players
      final usersResponse = await supabase
          .from('users') // Change to 'profiles' if your table is named profiles
          .select('id, full_name, profile_pic, username')
          .inFilter('id', playerIds);

      final usersMap = {for (var u in usersResponse) u['id']: u};

      // 4. Merge user details into the request objects
      for (var req in requests) {
        req['player'] = usersMap[req['player_id']];
      }

      return requests;
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to load requests: $e');
      return [];
    } 
  }

  void onSearchChanged(String query) {
    searchQuery.value = query.toLowerCase().trim();
  }

  Future<void> updateRequestStatus(String requestId, String status, String postId) async {
    try {
      // status should be 'accepted' or 'rejected'
      await supabase
          .from('match_requests')
          .update({'status': status})
          .eq('id', requestId);

      Get.snackbar(
        'Success',
        'Request $status successfully',
        colorText: Colors.white,
        backgroundColor: status == 'accepted' ? Colors.green.shade800 : Colors.red.shade800,
      );
      
      // Refresh recruitment posts to update slot counters if necessary
      await fetchRecruitmentPosts();
      update();
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to update request status: $e');
    }
  }

  Future<void> stopRecruitment(String postId) async {
    try {
      await Supabase.instance.client
          .from('match_recruitment_posts')
          .update({'status': 'closed'})
          .eq('id', postId);

      Get.back(); // Return to previous screen or refresh current view
      Get.snackbar(
        'Recruitment Stopped',
        'This recruitment post has been closed.',
        colorText: Colors.white,
        backgroundColor: Colors.red.shade800,
      );

      // Refresh data lists to reflect the change
      fetchRecruitmentPosts();
      logSuccess();
    } catch (e) {
      logError();
      Get.snackbar('Error', 'Failed to stop recruitment: $e');
    }
  }

  // Reusable sorting helper
  void sortPosts(List posts) {
    final currentUserId = read('userId') ?? supabase.auth.currentUser?.id;
    if (currentUserId != null) {
      posts.sort((a, b) {
        final List<dynamic> aRequesters = a['requester_ids'] ?? [];
        final List<dynamic> bRequesters = b['requester_ids'] ?? [];
        
        final bool aRequested = aRequesters.contains(currentUserId);
        final bool bRequested = bRequesters.contains(currentUserId);

        if (aRequested && !bRequested) return -1; // 'a' floats to top
        if (!aRequested && bRequested) return 1;  // 'b' floats to top
        return 0; 
      });
    }
  }


  @override
  void onClose() {
    groupNameCon.dispose();
    descriptionCon.dispose();
    searchController.dispose();
    super.onClose();
  }
}