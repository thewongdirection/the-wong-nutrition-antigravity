import '../models/nutrition_models.dart';

/// Curated Singapore Food Insights Database (SG FoodID) catalog & importer.
///
/// Contains information from Singapore Food Insights Database (SG FoodID)
/// from Health Promotion Board (https://pphtpc.hpb.gov.sg/web/sgfoodid).
class SgFoodIdCatalog {
  SgFoodIdCatalog._();

  static const String attribution =
      'Contains information from Singapore Food Insights Database (SG FoodID) '
      'from Health Promotion Board (https://pphtpc.hpb.gov.sg/web/sgfoodid).';

  static const String portalUrl =
      'https://www.hpb.gov.sg/healthy-living/food-and-beverage/sgfoodid/';

  static const List<FoodItem> items = [
    // Hawker Mains & Rice Dishes
    FoodItem(
      id: 'sgfid_chicken_rice_steamed',
      name: 'Hainanese Chicken Rice (Steamed)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (330g)',
      servingGrams: 330,
      calories: 525,
      proteinG: 22,
      carbsG: 64.5,
      fatG: 19.8,
      fiberG: 1.5,
      sodiumMg: 1280,
    ),
    FoodItem(
      id: 'sgfid_chicken_rice_roasted',
      name: 'Roasted Chicken Rice',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (340g)',
      servingGrams: 340,
      calories: 607,
      proteinG: 25,
      carbsG: 65,
      fatG: 27,
      fiberG: 1.4,
      sodiumMg: 1410,
    ),
    FoodItem(
      id: 'sgfid_chicken_rice_breast_less_oil',
      name: 'Steamed Chicken Breast Rice (Skinless)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (320g)',
      servingGrams: 320,
      calories: 445,
      proteinG: 34,
      carbsG: 58,
      fatG: 8.5,
      fiberG: 1.6,
      sodiumMg: 980,
    ),
    FoodItem(
      id: 'sgfid_nasi_lemak',
      name: 'Nasi Lemak with Fried Chicken Wing & Egg',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (360g)',
      servingGrams: 360,
      calories: 657,
      proteinG: 23.5,
      carbsG: 72,
      fatG: 30.5,
      fiberG: 3.2,
      sodiumMg: 1120,
    ),
    FoodItem(
      id: 'sgfid_char_siew_rice',
      name: 'Char Siew Rice',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (340g)',
      servingGrams: 340,
      calories: 605,
      proteinG: 24,
      carbsG: 76,
      fatG: 22.5,
      sugarG: 14,
      sodiumMg: 1320,
    ),
    FoodItem(
      id: 'sgfid_duck_rice_braised',
      name: 'Braised Duck Rice',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (340g)',
      servingGrams: 340,
      calories: 562,
      proteinG: 28,
      carbsG: 68,
      fatG: 19.5,
      sodiumMg: 1460,
    ),
    FoodItem(
      id: 'sgfid_cai_fan_balanced',
      name: 'Economy Rice (Cai Fan: Steamed Fish, 2 Veg, Brown Rice)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (380g)',
      servingGrams: 380,
      calories: 470,
      proteinG: 31,
      carbsG: 56,
      fatG: 12.5,
      fiberG: 5.8,
      sodiumMg: 890,
    ),
    FoodItem(
      id: 'sgfid_thunder_tea_rice',
      name: 'Thunder Tea Rice (Lei Cha) with Brown Rice',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 bowl (420g)',
      servingGrams: 420,
      calories: 485,
      proteinG: 19,
      carbsG: 64,
      fatG: 16.5,
      fiberG: 8.4,
      sodiumMg: 780,
    ),
    FoodItem(
      id: 'sgfid_chicken_briyani',
      name: 'Chicken Briyani',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Rice',
      servingLabel: '1 plate (430g)',
      servingGrams: 430,
      calories: 752,
      proteinG: 32,
      carbsG: 94,
      fatG: 27.5,
      fiberG: 4.0,
      sodiumMg: 1390,
    ),
    FoodItem(
      id: 'sgfid_bak_kut_teh',
      name: 'Bak Kut Teh (Pork Rib Soup) with White Rice',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Soups & Porridge',
      servingLabel: '1 set (520g)',
      servingGrams: 520,
      calories: 590,
      proteinG: 34,
      carbsG: 54,
      fatG: 26,
      sodiumMg: 1850,
    ),
    FoodItem(
      id: 'sgfid_fish_porridge',
      name: 'Sliced Fish Porridge (Teochew Style)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Soups & Porridge',
      servingLabel: '1 bowl (480g)',
      servingGrams: 480,
      calories: 325,
      proteinG: 24,
      carbsG: 46,
      fatG: 4.5,
      fiberG: 1.2,
      sodiumMg: 1120,
    ),
    FoodItem(
      id: 'sgfid_century_egg_porridge',
      name: 'Pork & Century Egg Congee',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Soups & Porridge',
      servingLabel: '1 bowl (460g)',
      servingGrams: 460,
      calories: 365,
      proteinG: 20,
      carbsG: 48,
      fatG: 10,
      sodiumMg: 1290,
    ),

    // Hawker Noodles & Soups
    FoodItem(
      id: 'sgfid_sliced_fish_soup_bee_hoon',
      name: 'Sliced Fish Soup with Thick Bee Hoon (Clear)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (520g)',
      servingGrams: 520,
      calories: 390,
      proteinG: 27,
      carbsG: 55,
      fatG: 6.2,
      fiberG: 2.1,
      sodiumMg: 1380,
    ),
    FoodItem(
      id: 'sgfid_laksa',
      name: 'Katong Laksa',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (540g)',
      servingGrams: 540,
      calories: 613,
      proteinG: 21,
      carbsG: 64,
      fatG: 30.5,
      fiberG: 3.1,
      sodiumMg: 1940,
    ),
    FoodItem(
      id: 'sgfid_char_kway_teow',
      name: 'Char Kway Teow',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 plate (380g)',
      servingGrams: 380,
      calories: 744,
      proteinG: 23,
      carbsG: 76,
      fatG: 38.5,
      fiberG: 2.8,
      sodiumMg: 1460,
    ),
    FoodItem(
      id: 'sgfid_wanton_mee_dry',
      name: 'Wanton Mee (Dry)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 plate (310g)',
      servingGrams: 310,
      calories: 411,
      proteinG: 19,
      carbsG: 56,
      fatG: 12.2,
      fiberG: 2.5,
      sodiumMg: 1420,
    ),
    FoodItem(
      id: 'sgfid_bak_chor_mee',
      name: 'Bak Chor Mee (Minced Pork Noodles, Dry)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (350g)',
      servingGrams: 350,
      calories: 511,
      proteinG: 24,
      carbsG: 58,
      fatG: 20.5,
      sodiumMg: 1680,
    ),
    FoodItem(
      id: 'sgfid_ban_mian',
      name: 'Ban Mian (Handmade Noodle Soup)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (540g)',
      servingGrams: 540,
      calories: 475,
      proteinG: 26,
      carbsG: 66,
      fatG: 11.5,
      fiberG: 3.2,
      sodiumMg: 1620,
    ),
    FoodItem(
      id: 'sgfid_yong_tau_foo_soup',
      name: 'Yong Tau Foo (6 Items, Clear Soup, Bee Hoon)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (520g)',
      servingGrams: 520,
      calories: 385,
      proteinG: 22,
      carbsG: 48,
      fatG: 11.2,
      fiberG: 4.5,
      sodiumMg: 1490,
    ),
    FoodItem(
      id: 'sgfid_hokkien_mee',
      name: 'Fried Hokkien Prawn Mee',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 plate (390g)',
      servingGrams: 390,
      calories: 617,
      proteinG: 24,
      carbsG: 72,
      fatG: 25.5,
      sodiumMg: 1650,
    ),
    FoodItem(
      id: 'sgfid_mee_soto',
      name: 'Mee Soto Ayam',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (520g)',
      servingGrams: 520,
      calories: 433,
      proteinG: 21,
      carbsG: 57,
      fatG: 13.5,
      sodiumMg: 1820,
    ),
    FoodItem(
      id: 'sgfid_mee_rebus',
      name: 'Mee Rebus',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (470g)',
      servingGrams: 470,
      calories: 558,
      proteinG: 18,
      carbsG: 81,
      fatG: 18,
      sugarG: 16,
      sodiumMg: 1580,
    ),
    FoodItem(
      id: 'sgfid_fishball_noodle_soup',
      name: 'Fishball Kway Teow Soup',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (480g)',
      servingGrams: 480,
      calories: 356,
      proteinG: 17,
      carbsG: 54,
      fatG: 7.5,
      sodiumMg: 1510,
    ),
    FoodItem(
      id: 'sgfid_beef_kway_teow_soup',
      name: 'Sliced Beef Hor Fun Soup',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Hawker Noodles',
      servingLabel: '1 bowl (510g)',
      servingGrams: 510,
      calories: 455,
      proteinG: 29,
      carbsG: 56,
      fatG: 12.4,
      sodiumMg: 1490,
    ),

    // Breakfast & Kopitiam
    FoodItem(
      id: 'sgfid_kaya_butter_toast',
      name: 'Kaya Butter Toast (2 Slices)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 set (95g)',
      servingGrams: 95,
      calories: 292,
      proteinG: 6.4,
      carbsG: 41,
      fatG: 11.4,
      sugarG: 15.2,
      sodiumMg: 340,
    ),
    FoodItem(
      id: 'sgfid_soft_boiled_eggs',
      name: 'Soft-Boiled Eggs (2 Large)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '2 eggs (110g)',
      servingGrams: 110,
      calories: 156,
      proteinG: 13.2,
      carbsG: 1.2,
      fatG: 10.6,
      sodiumMg: 145,
    ),
    FoodItem(
      id: 'sgfid_roti_prata_plain',
      name: 'Roti Prata (Plain, 1 Piece)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 piece (85g)',
      servingGrams: 85,
      calories: 256,
      proteinG: 5.8,
      carbsG: 36.5,
      fatG: 9.6,
      sodiumMg: 410,
    ),
    FoodItem(
      id: 'sgfid_roti_prata_egg',
      name: 'Roti Prata (Egg, 1 Piece)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 piece (130g)',
      servingGrams: 130,
      calories: 325,
      proteinG: 11.5,
      carbsG: 38,
      fatG: 14.2,
      sodiumMg: 495,
    ),
    FoodItem(
      id: 'sgfid_thosai_plain',
      name: 'Plain Thosai with Sambar',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 serving (160g)',
      servingGrams: 160,
      calories: 215,
      proteinG: 6.8,
      carbsG: 37,
      fatG: 4.4,
      fiberG: 3.1,
      sodiumMg: 520,
    ),
    FoodItem(
      id: 'sgfid_chwee_kueh',
      name: 'Chwee Kueh (4 Pieces with Chai Poh)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '4 pieces (220g)',
      servingGrams: 220,
      calories: 350,
      proteinG: 4.5,
      carbsG: 52,
      fatG: 13.8,
      sodiumMg: 890,
    ),
    FoodItem(
      id: 'sgfid_econ_bee_hoon',
      name: 'Economical Fried Bee Hoon with Egg',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 plate (260g)',
      servingGrams: 260,
      calories: 445,
      proteinG: 13.5,
      carbsG: 62,
      fatG: 15.8,
      sodiumMg: 920,
    ),
    FoodItem(
      id: 'sgfid_chee_cheong_fun',
      name: 'Chee Cheong Fun (2 Rolls with Sweet Sauce)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 serving (200g)',
      servingGrams: 200,
      calories: 268,
      proteinG: 4.8,
      carbsG: 51,
      fatG: 5.0,
      sugarG: 9.5,
      sodiumMg: 680,
    ),

    // Kopitiam & Local Drinks (with Nutri-Grade)
    FoodItem(
      id: 'sgfid_kopi_o_kosong',
      name: 'Kopi O Kosong (Black Coffee, No Sugar)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 33,
      proteinG: 0.4,
      carbsG: 7.4,
      fatG: 0.2,
      sugarG: 0,
      nutriGrade: 'A',
    ),
    FoodItem(
      id: 'sgfid_kopi_o_siew_dai',
      name: 'Kopi O Siew Dai (Less Sugar)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 68,
      proteinG: 0.4,
      carbsG: 16.2,
      fatG: 0.2,
      sugarG: 8.8,
      nutriGrade: 'B',
    ),
    FoodItem(
      id: 'sgfid_kopi_regular',
      name: 'Kopi (Coffee with Condensed Milk)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 193,
      proteinG: 3.1,
      carbsG: 26.8,
      fatG: 8.1,
      sugarG: 19.1,
      nutriGrade: 'C',
    ),
    FoodItem(
      id: 'sgfid_kopi_c_kosong',
      name: 'Kopi C Kosong (Evaporated Milk, No Sugar)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 82,
      proteinG: 2.6,
      carbsG: 9.8,
      fatG: 3.6,
      sugarG: 2.5,
      nutriGrade: 'B',
    ),
    FoodItem(
      id: 'sgfid_teh_o_kosong',
      name: 'Teh O Kosong (Black Tea, No Sugar)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 4,
      proteinG: 0,
      carbsG: 1,
      fatG: 0,
      sugarG: 0,
      nutriGrade: 'A',
    ),
    FoodItem(
      id: 'sgfid_teh_c_siew_dai',
      name: 'Teh C Siew Dai (Evaporated Milk, Less Sugar)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 108,
      proteinG: 2.5,
      carbsG: 16.5,
      fatG: 3.4,
      sugarG: 12.2,
      nutriGrade: 'B',
    ),
    FoodItem(
      id: 'sgfid_teh_tarik',
      name: 'Teh Tarik',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 185,
      proteinG: 3.4,
      carbsG: 28,
      fatG: 6.5,
      sugarG: 22.5,
      nutriGrade: 'C',
    ),
    FoodItem(
      id: 'sgfid_soya_bean_unsweetened',
      name: 'Fresh Soya Bean Milk (Unsweetened)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (300ml)',
      servingGrams: 300,
      calories: 112,
      proteinG: 10.2,
      carbsG: 5.8,
      fatG: 5.4,
      sugarG: 1.8,
      nutriGrade: 'A',
    ),
    FoodItem(
      id: 'sgfid_milo_o_kosong',
      name: 'Milo O Kosong (Hot)',
      brand: 'Kopitiam · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (250ml)',
      servingGrams: 250,
      calories: 118,
      proteinG: 3.6,
      carbsG: 19.5,
      fatG: 2.8,
      sugarG: 11.4,
      nutriGrade: 'B',
    ),
    FoodItem(
      id: 'sgfid_barley_less_sugar',
      name: 'Homemade Barley Drink (Less Sugar)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Local Drinks',
      servingLabel: '1 cup (300ml)',
      servingGrams: 300,
      calories: 92,
      proteinG: 1.1,
      carbsG: 21.5,
      fatG: 0.2,
      sugarG: 10.5,
      nutriGrade: 'B',
    ),

    // Snacks, Sides & Clean Staples
    FoodItem(
      id: 'sgfid_satay_chicken_5',
      name: 'Chicken Satay (5 Sticks with Peanut Sauce)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Snacks & Sides',
      servingLabel: '5 sticks (150g)',
      servingGrams: 150,
      calories: 328,
      proteinG: 24.5,
      carbsG: 16.2,
      fatG: 18.4,
      sugarG: 9.2,
      sodiumMg: 640,
    ),
    FoodItem(
      id: 'sgfid_popiah',
      name: 'Fresh Popiah (1 Roll)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Snacks & Sides',
      servingLabel: '1 roll (165g)',
      servingGrams: 165,
      calories: 188,
      proteinG: 7.2,
      carbsG: 25.4,
      fatG: 6.4,
      fiberG: 3.5,
      sodiumMg: 540,
    ),
    FoodItem(
      id: 'sgfid_tau_huay_less_syrup',
      name: 'Beancurd (Tau Huay, Less Syrup)',
      brand: 'SG Hawker · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Snacks & Sides',
      servingLabel: '1 bowl (260g)',
      servingGrams: 260,
      calories: 148,
      proteinG: 8.8,
      carbsG: 18.5,
      fatG: 4.2,
      sugarG: 12.5,
    ),
    FoodItem(
      id: 'sgfid_grilled_chicken_bowl',
      name: 'Grilled Chicken Breast & Brown Rice Bowl',
      brand: 'Clean Prep · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'High Protein',
      servingLabel: '1 bowl (380g)',
      servingGrams: 380,
      calories: 540,
      proteinG: 46,
      carbsG: 52,
      fatG: 14,
      fiberG: 6.2,
      sodiumMg: 520,
    ),
    FoodItem(
      id: 'sgfid_salmon_poke_bowl',
      name: 'Salmon Poke Bowl with Edamame & Brown Rice',
      brand: 'Clean Prep · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'High Protein',
      servingLabel: '1 bowl (400g)',
      servingGrams: 400,
      calories: 610,
      proteinG: 42,
      carbsG: 58,
      fatG: 22,
      fiberG: 7.4,
      sodiumMg: 760,
    ),
    FoodItem(
      id: 'sgfid_avocado_sourdough',
      name: 'Avocado Sourdough Toast with Poached Egg',
      brand: 'Cafe · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Breakfast',
      servingLabel: '1 serving (190g)',
      servingGrams: 190,
      calories: 340,
      proteinG: 12,
      carbsG: 34,
      fatG: 18,
      fiberG: 6.8,
      sodiumMg: 380,
    ),
    FoodItem(
      id: 'sgfid_greek_yogurt_berries',
      name: 'Greek Yogurt (0% Fat) & Mixed Berries',
      brand: 'Clean Prep · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'High Protein',
      servingLabel: '1 bowl (220g)',
      servingGrams: 220,
      calories: 220,
      proteinG: 20,
      carbsG: 24,
      fatG: 4,
      fiberG: 3.6,
      sugarG: 12,
    ),
    FoodItem(
      id: 'sgfid_whey_protein_shake',
      name: 'Whey Protein Isolate Shake (1 Scoop, Water)',
      brand: 'Supplement · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'High Protein',
      servingLabel: '1 scoop (32g)',
      servingGrams: 32,
      calories: 120,
      proteinG: 26,
      carbsG: 2,
      fatG: 1,
      sugarG: 1,
      sodiumMg: 120,
    ),
    FoodItem(
      id: 'sgfid_steamed_white_rice',
      name: 'Cooked White Rice (Jasmine)',
      brand: 'Staple · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Staples',
      servingLabel: '1 bowl (200g)',
      servingGrams: 200,
      calories: 260,
      proteinG: 5.2,
      carbsG: 57.2,
      fatG: 0.6,
      fiberG: 0.8,
    ),
    FoodItem(
      id: 'sgfid_steamed_brown_rice',
      name: 'Cooked Brown Rice',
      brand: 'Staple · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Staples',
      servingLabel: '1 bowl (200g)',
      servingGrams: 200,
      calories: 232,
      proteinG: 5.4,
      carbsG: 48.2,
      fatG: 1.8,
      fiberG: 3.6,
    ),
    FoodItem(
      id: 'sgfid_banana_pisang',
      name: 'Banana (Medium, Pisang Berangan)',
      brand: 'Fruit · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Fruits',
      servingLabel: '1 medium (118g)',
      servingGrams: 118,
      calories: 105,
      proteinG: 1.3,
      carbsG: 27,
      fatG: 0.4,
      fiberG: 3.1,
      sugarG: 14.4,
    ),
    FoodItem(
      id: 'sgfid_papaya_slice',
      name: 'Fresh Papaya Slice',
      brand: 'Fruit · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Fruits',
      servingLabel: '1 slice (150g)',
      servingGrams: 150,
      calories: 64,
      proteinG: 0.7,
      carbsG: 16.2,
      fatG: 0.4,
      fiberG: 2.6,
      sugarG: 11.7,
    ),
    FoodItem(
      id: 'sgfid_roasted_almonds',
      name: 'Roasted Almonds (Unsalted)',
      brand: 'Snack · HPB SG FoodID',
      source: FoodSource.sgFoodId,
      category: 'Snacks & Sides',
      servingLabel: '1 handful (30g)',
      servingGrams: 30,
      calories: 174,
      proteinG: 6.3,
      carbsG: 6.1,
      fatG: 15.2,
      fiberG: 3.5,
    ),
  ];

  static List<FoodItem> search(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return items;
    final tokens = normalized.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return items.where((item) {
      final hay = '${item.name} ${item.category} ${item.brand}'.toLowerCase();
      return tokens.every(hay.contains);
    }).toList();
  }

  static const int maxCsvBytes = 512 * 1024;
  static final RegExp _firstNumber = RegExp(r'\d+(?:\.\d+)?');

  static String _stripCsvFormula(String raw) {
    // Control characters go first: one in front of "=" would hide the
    // formula from the strip below and then be removed by a later clean.
    var value = InputSanitizer.cleanText(raw, maxLength: raw.length);
    while (value.isNotEmpty && '=+-@|'.contains(value[0])) {
      value = value.substring(1).trim();
    }
    return value;
  }

  /// Safely parses CSV exported from HPB SG FoodID (with input size cap, row cap & formula-injection stripping).
  static List<FoodItem> parseSgFoodIdCsv(String csvContent, {int maxRows = 200}) {
    if (csvContent.trim().isEmpty) return const [];
    final bounded = csvContent.length > maxCsvBytes
        ? csvContent.substring(0, maxCsvBytes)
        : csvContent;
    final lines = bounded
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return const [];

    final headers = _splitCsvLine(lines.first).map((h) => h.toLowerCase().trim()).toList();
    int findCol(List<String> candidates) {
      for (final c in candidates) {
        final idx = headers.indexWhere((h) => h.contains(c));
        if (idx != -1) return idx;
      }
      return -1;
    }

    final nameIdx = findCol(['food name', 'name', 'food', 'item', 'description']);
    final kcalIdx = findCol(['energy (kcal)', 'energy', 'kcal', 'calories']);
    final protIdx = findCol(['protein']);
    final carbIdx = findCol(['carbohydrate', 'carbs', 'carb']);
    final fatIdx = findCol(['total fat', 'fat']);
    final fiberIdx = findCol(['dietary fibre', 'fiber', 'fibre']);
    final sugarIdx = findCol(['sugar']);
    final sodiumIdx = findCol(['sodium']);
    final servingIdx = findCol(['serving', 'portion', 'per serving']);

    if (nameIdx == -1 || kcalIdx == -1) return const [];

    final parsed = <FoodItem>[];
    final limit = lines.length - 1 < maxRows ? lines.length - 1 : maxRows;
    for (int i = 1; i <= limit; i++) {
      final cols = _splitCsvLine(lines[i]);
      if (nameIdx >= cols.length || kcalIdx >= cols.length) continue;

      final name = InputSanitizer.cleanText(
        _stripCsvFormula(cols[nameIdx]),
        maxLength: 160,
      );
      if (name.isEmpty) continue;

      double readNum(int idx) {
        if (idx < 0 || idx >= cols.length) return 0;
        final match = _firstNumber.firstMatch(cols[idx]);
        if (match == null) return 0;
        return double.tryParse(match.group(0)!) ?? 0;
      }

      final rawServing = (servingIdx >= 0 && servingIdx < cols.length)
          ? _stripCsvFormula(cols[servingIdx])
          : '';
      final serving = InputSanitizer.cleanText(
        rawServing,
        maxLength: 80,
        fallback: '100g',
      );

      parsed.add(
        FoodItem(
          id: 'sgfid_import_${DateTime.now().millisecondsSinceEpoch}_$i',
          name: name,
          brand: 'Imported · HPB SG FoodID',
          source: FoodSource.sgFoodId,
          category: 'SG FoodID Import',
          servingLabel: serving,
          servingGrams: 100,
          calories: InputSanitizer.clampDouble(readNum(kcalIdx), 0, 10000),
          proteinG: InputSanitizer.clampDouble(readNum(protIdx), 0, 1000),
          carbsG: InputSanitizer.clampDouble(readNum(carbIdx), 0, 2000),
          fatG: InputSanitizer.clampDouble(readNum(fatIdx), 0, 1000),
          fiberG: InputSanitizer.clampDouble(readNum(fiberIdx), 0, 300),
          sugarG: InputSanitizer.clampDouble(readNum(sugarIdx), 0, 500),
          sodiumMg: InputSanitizer.clampDouble(readNum(sodiumIdx), 0, 30000),
        ),
      );
    }
    return parsed;
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final current = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString());
    return result;
  }
}
