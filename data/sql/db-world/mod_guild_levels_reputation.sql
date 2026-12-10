-- Guild reputation and achievements from patch-440-TEST-guildlevel.MPQ (WotLK 12340).
-- AzerothCore loads by column position. The legacy *_koKR columns are the frFR DBC slots.

DELETE FROM `faction_dbc` WHERE `ID` IN (1161, 1162);
INSERT INTO `faction_dbc` (`ID`, `ReputationIndex`, `ReputationRaceMask_1`, `ReputationFlags_1`, `ParentFactionID`,
    `Name_Lang_enUS`, `Name_Lang_koKR`, `Name_Lang_Mask`) VALUES
(1161, 105, 2097151, 12, 0, 'GmFactory', 'GmFactory', 5),
(1162, 106, 2097151, 4, 1161, 'Guild', 'Guilde', 5);

DELETE FROM `achievement_category_dbc` WHERE `ID` IN (16003);
INSERT INTO `achievement_category_dbc` (`ID`, `Parent`, `Name_Lang_koKR`, `Name_Lang_Mask`, `Ui_Order`) VALUES
(16003, 16001, 'Guilde', 16712190, 2);

DELETE FROM `achievement_dbc` WHERE `ID` IN (5104, 5105);
INSERT INTO `achievement_dbc` (`ID`, `Faction`, `Instance_Id`, `Title_Lang_koKR`, `Title_Lang_Mask`,
    `Description_Lang_koKR`, `Description_Lang_Mask`, `Category`, `Points`, `Ui_Order`, `IconID`,
    `Reward_Lang_Mask`, `Minimum_Criteria`) VALUES
(5104, -1, -1, 'Amicale de la guilde', 16712190, 'Être amical avec la guilde, débloque les avantages de guilde', 16712190, 16003, 10, 1, 2637, 16712174, 1),
(5105, -1, -1, 'Un digne représentant', 16712190, 'Être exalté avec la guilde', 16712190, 16003, 10, 2, 2637, 16712174, 1);

DELETE FROM `achievement_criteria_dbc` WHERE `ID` IN (14004, 14005);
INSERT INTO `achievement_criteria_dbc` (`ID`, `Achievement_Id`, `Type`, `Asset_Id`, `Quantity`,
    `Description_Lang_koKR`, `Description_Lang_Mask`, `Flags`, `Ui_Order`) VALUES
(14004, 5104, 46, 1162, 3000, 'Être amical avec la guilde', 16712190, 2, 1),
(14005, 5105, 46, 1162, 42000, 'Être exalté avec la guilde', 16712190, 2, 1);
